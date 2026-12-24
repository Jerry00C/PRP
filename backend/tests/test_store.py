"""The backend's data access (prp_backend.store) on the real tables: load, apply with version check, idempotency
and change log; one user never sees another's data."""
import uuid

import pytest

from prp_backend.rows import Ops, Row
from prp_backend.store import Conflict, Store


def ops(*rows_, delete=(), clear=()):
    o = Ops(clear=list(clear))
    for k, i in delete:
        o.remove(k, i)
    for r in rows_:
        o.put(r)
    return o


def row(id, title="t", kind="sessions", date="2026-12-19"):
    return Row(kind, id, date, {"id": id, "title": title})


@pytest.fixture()
def store(pg_uri):
    s = Store(pg_uri)
    yield s
    s.close()


def test_apply_then_load_with_versions(store, user):
    r = store.apply(user, "health", ops(row("s1"), row("s2")), actor="user")
    assert r.versions == {("sessions", "s1"): 1, ("sessions", "s2"): 1}
    store.apply(user, "health", ops(row("s1", "改")), actor="user")
    rows_ = {(x.kind, x.id): x for x in store.load(user, "health")}
    assert rows_[("sessions", "s1")].payload["title"] == "改"
    assert rows_[("sessions", "s1")].version == 2 and rows_[("sessions", "s2")].version == 1
    assert rows_[("sessions", "s1")].date == "2026-12-19"


def test_clear_then_delete_then_upsert(store, user):
    store.apply(user, "health", ops(row("s1"), row("m1", kind="meals"), row("m2", kind="meals")), actor="user")
    store.apply(user, "health", ops(row("m3", kind="meals"), delete=[("sessions", "s1")], clear=["meals"]), actor="user")
    assert sorted((x.kind, x.id) for x in store.load(user, "health")) == [("meals", "m3")]


def test_modules_and_users_are_separate(store, user, db):
    other = str(uuid.uuid4())
    db.execute("insert into auth.users (id) values (%s)", (other,))
    store.apply(user, "health", ops(row("s1")), actor="user")
    store.apply(user, "mind", ops(row("e1", kind="entries")), actor="user")
    store.apply(other, "health", ops(row("s1", "别人的")), actor="user")
    assert [x.id for x in store.load(user, "mind")] == ["e1"]
    assert store.load(user, "health")[0].payload["title"] == "t"
    store.apply(other, "health", ops(clear=["sessions"]), actor="user")
    assert len(store.load(user, "health")) == 1


def test_expected_version_conflict_writes_nothing(store, user):
    store.apply(user, "health", ops(row("s1")), actor="user")
    store.apply(user, "health", ops(row("s1", "别处改的")), actor="admin")        # now version 2
    with pytest.raises(Conflict) as e:
        store.apply(user, "health", ops(row("s1", "AI 改"), row("s2")), actor="ai",
                    expect={("sessions", "s1"): 1})
    assert e.value.keys == [("sessions", "s1")]
    assert e.value.current == {("sessions", "s1"): 2}
    assert [x.payload["title"] for x in store.load(user, "health")] == ["别处改的"]    # s2 not written either


def test_expect_missing_means_must_not_exist(store, user):
    store.apply(user, "health", ops(row("s1")), actor="user")
    with pytest.raises(Conflict):
        store.apply(user, "health", ops(row("s1")), actor="ai", expect={("sessions", "s1"): None})
    store.apply(user, "health", ops(row("s9")), actor="ai", expect={("sessions", "s9"): None})


def test_same_request_id_runs_once_and_replays_the_answer(store, user):
    first = store.apply(user, "health", ops(row("s1")), actor="ai", request_id="req-1", response={"ok": 1})
    again = store.apply(user, "health", ops(row("s1", "第二次")), actor="ai", request_id="req-1", response={"ok": 2})
    assert again.replayed and again.response == {"ok": 1}
    assert not first.replayed
    assert store.load(user, "health")[0].payload["title"] == "t"
    assert store.load(user, "health")[0].version == 1
    assert store.find_request(user, "req-1") == {"ok": 1}
    assert store.find_request(user, "nope") is None


def test_change_log_keeps_actor_request_before_and_after(store, user, db):
    store.apply(user, "health", ops(row("s1"), row("s2")), actor="user")
    store.apply(user, "health", ops(row("s1", "改"), delete=[("sessions", "s2")]), actor="ai", request_id="r9")
    log = db.execute("select actor, request_id, before, ops from public.change_log where user_id = %s order by id",
                     (user,)).fetchall()
    assert [x[0] for x in log] == ["user", "ai"]
    actor, rid, before, after = log[1]
    assert rid == "r9"
    assert {(b["kind"], b["id"]): b["payload"]["title"] for b in before} == {("sessions", "s1"): "t", ("sessions", "s2"): "t"}
    assert after["upsert"][0]["payload"]["title"] == "改" and after["delete"] == [{"kind": "sessions", "id": "s2"}]


def test_empty_ops_write_nothing(store, user, db):
    r = store.apply(user, "health", Ops(), actor="user")
    assert r.versions == {}
    assert db.execute("select count(*) from public.change_log").fetchone()[0] == 0


def test_app_function_bumps_versions_too(store, user, db):
    """The App still writes through items_apply until it switches to the API: versions must move there as well."""
    store.apply(user, "health", ops(row("s1")), actor="user")
    db.execute("select set_config('request.jwt.claims', %s, false)", (f'{{"sub":"{user}"}}',))
    db.execute("""select public.items_apply('health', '{"upsert":[{"kind":"sessions","id":"s1","date":null,"payload":{"id":"s1"}}]}')""")
    assert store.load(user, "health")[0].version == 2
