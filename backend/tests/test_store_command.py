"""Store.command: one write as the API runs it — the rule runs on rows read inside the same transaction, with the
user's writes to a module one at a time, Idempotency-Key replay (same request only), `expect`, dry run, change log."""
import threading

import pytest

from prp_backend.rows import Ops, Row
from prp_backend.store import Conflict, IdempotencyMismatch, Store


@pytest.fixture()
def store(pg_uri):
    s = Store(pg_uri)
    yield s
    s.close()


def put(id, title="t"):
    o = Ops()
    o.put(Row("sessions", id, "2026-12-19", {"id": id, "title": title}))
    return o


def rename(id, title):
    """A rule: renames a row that must exist."""
    def run(rows):
        r = next((r for r in rows if r.id == id), None)
        if r is None:
            raise LookupError("没有这条")
        return put(id, title), {"was": r.payload["title"]}
    return run


def log_rows(db, user):
    return db.execute("select actor, request_id, ops, before, response from public.change_log where user_id = %s order by id",
                      (user,)).fetchall()


def test_runs_the_rule_on_current_rows_and_writes(store, user, db):
    store.apply(user, "health", put("s1", "旧"), actor="user")
    r = store.command(user, "health", rename("s1", "新"), actor="ai", request_id="k1", fingerprint="f")
    assert r.body == {"result": {"was": "旧"}, "changes": put("s1", "新").json(), "versions": {"sessions/s1": 2}}
    assert not r.replayed and not r.dry_run
    assert store.load(user, "health")[0].payload["title"] == "新"
    actor, rid, ops, before, response = log_rows(db, user)[-1]
    assert (actor, rid) == ("ai", "k1")
    assert before == [{"kind": "sessions", "id": "s1", "payload": {"id": "s1", "title": "旧"}, "version": 1}]
    assert response["body"] == r.body and response["fingerprint"] == "f"


def test_same_key_returns_the_first_answer_without_running_again(store, user):
    store.apply(user, "health", put("s1", "旧"), actor="user")
    first = store.command(user, "health", rename("s1", "新"), actor="user", request_id="k1", fingerprint="f")
    calls = []

    def again(rows):
        calls.append(1)
        return put("s1", "又改"), None
    second = store.command(user, "health", again, actor="user", request_id="k1", fingerprint="f")
    assert second.replayed and second.body == first.body and calls == []
    assert store.load(user, "health")[0].payload["title"] == "新"


def test_same_key_for_another_request_is_refused(store, user):
    store.apply(user, "health", put("s1"), actor="user")
    store.command(user, "health", rename("s1", "新"), actor="user", request_id="k1", fingerprint="f1")
    with pytest.raises(IdempotencyMismatch):
        store.command(user, "health", rename("s1", "x"), actor="user", request_id="k1", fingerprint="f2")


def test_keys_are_per_user(store, user, db):
    import uuid
    other = str(uuid.uuid4())
    db.execute("insert into auth.users (id) values (%s)", (other,))
    for u in (user, other):
        store.apply(u, "health", put("s1", "旧"), actor="user")
        r = store.command(u, "health", rename("s1", u), actor="user", request_id="same", fingerprint="f")
        assert not r.replayed


def test_rule_error_writes_nothing_and_the_key_stays_free(store, user, db):
    with pytest.raises(LookupError):
        store.command(user, "health", rename("s1", "x"), actor="user", request_id="k1", fingerprint="f")
    assert store.load(user, "health") == [] and log_rows(db, user) == []
    store.apply(user, "health", put("s1"), actor="user")
    assert not store.command(user, "health", rename("s1", "x"), actor="user", request_id="k1", fingerprint="f").replayed


def test_expect_conflict_writes_nothing(store, user, db):
    store.apply(user, "health", put("s1"), actor="user")
    store.apply(user, "health", put("s1", "别人改的"), actor="user")
    with pytest.raises(Conflict) as e:
        store.command(user, "health", rename("s1", "x"), actor="user", expect={("sessions", "s1"): 1}, fingerprint="f")
    assert e.value.current == {("sessions", "s1"): 2}
    assert store.load(user, "health")[0].payload["title"] == "别人改的"
    r = store.command(user, "health", rename("s1", "x"), actor="user", expect={("sessions", "s1"): 2}, fingerprint="f")
    assert r.body["versions"] == {"sessions/s1": 3}


def test_dry_run_returns_the_changes_and_rows_before_without_writing(store, user, db):
    store.apply(user, "health", put("s1", "旧"), actor="user")
    n = len(log_rows(db, user))
    r = store.command(user, "health", rename("s1", "新"), actor="user", request_id="k1", fingerprint="f", dry_run=True)
    assert r.dry_run and r.body["changes"] == put("s1", "新").json() and r.body["versions"] == {}
    assert r.body["before"] == [{"kind": "sessions", "id": "s1", "payload": {"id": "s1", "title": "旧"}, "version": 1}]
    assert store.load(user, "health")[0].payload["title"] == "旧" and len(log_rows(db, user)) == n
    assert not store.command(user, "health", rename("s1", "新"), actor="user", request_id="k1", fingerprint="f").replayed


def test_no_change_writes_no_log(store, user, db):
    store.apply(user, "health", put("s1"), actor="user")
    n = len(log_rows(db, user))
    r = store.command(user, "health", lambda rows: (Ops(), {"same": True}), actor="user", request_id="k1", fingerprint="f")
    assert r.body == {"result": {"same": True}, "changes": Ops().json(), "versions": {}}
    assert len(log_rows(db, user)) == n


def test_writes_of_one_user_run_one_at_a_time(store, user):
    """Two counters read-modify-write at once: with the per-user lock neither update is lost."""
    o = Ops()
    o.put(Row("prefs", "n", None, 0))
    store.apply(user, "health", o, actor="user")
    gate = threading.Barrier(2)

    def bump(rows):
        n = next(r.payload for r in rows if r.id == "n")
        out = Ops()
        out.put(Row("prefs", "n", None, n + 1))
        return out, n + 1

    def worker():
        gate.wait()
        for _ in range(10):
            store.command(user, "health", bump, actor="user", fingerprint="f")
    ts = [threading.Thread(target=worker) for _ in range(2)]
    for t in ts:
        t.start()
    for t in ts:
        t.join()
    assert next(r.payload for r in store.load(user, "health") if r.id == "n") == 20
