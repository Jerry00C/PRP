"""The App's data path through the backend: `GET /v1/{module}/rows` (what items_load gave) and `POST /v1/{module}/ops`
(what items_apply took). Each row written must be one the backend can read; payloads are kept exactly as sent.
Writes get the same treatment as every other write: one at a time per user, Idempotency-Key, actor, change_log."""
import json

from test_api_write import client, h, log, seed, store  # noqa: F401  (fixtures)

SESSION = {"id": "s_x", "date": "2026-11-25", "type": "weight", "order": 0, "status": "planned"}


def ops(**kw):
    return {"clear": kw.get("clear", []), "delete": kw.get("delete", []), "upsert": kw.get("upsert", [])}


def test_rows_are_what_was_written(client, store, user):  # noqa: F811
    seed(store, user, "health")
    rows = client.get("/v1/health/rows", headers=h(user)).json()
    stored = {(r.kind, r.id): r for r in store.load(user, "health")}
    assert len(rows) == len(stored) > 0
    for r in rows:
        s = stored[(r["kind"], r["id"])]
        assert (r["date"], r["payload"], r["version"]) == (s.date, s.payload, s.version)


def test_ops_write_rows_as_sent(client, store, user, db):  # noqa: F811
    payload = {**SESSION, "title": "推", "plannedMin": 30, "x_extra": 1.5}      # unknown fields are kept, as Swift may add them
    r = client.post("/v1/health/ops", json=ops(upsert=[{"kind": "sessions", "id": "s_x", "date": "2026-11-25", "payload": payload}]),
                    headers=h(user, "k1"))
    assert r.status_code == 200, r.json()
    assert r.json()["versions"] == {"sessions/s_x": 1}
    [row] = store.load(user, "health")
    assert (row.kind, row.id, row.date, row.payload) == ("sessions", "s_x", "2026-11-25", payload)
    again = client.post("/v1/health/ops", json=ops(upsert=[{"kind": "sessions", "id": "s_x", "date": "2026-11-25", "payload": payload}]),
                        headers=h(user, "k1"))
    assert again.json()["replayed"] is True
    assert log(db, user) == [("user", "k1", "health")]
    r = client.post("/v1/health/ops", json=ops(delete=[{"kind": "sessions", "id": "s_x"}]), headers=h(user))
    assert r.status_code == 200 and store.load(user, "health") == []


def test_clear_and_meta_rows(client, store, user):  # noqa: F811
    seed(store, user, "health")
    up = [{"kind": "meta", "id": "unit", "date": None, "payload": "kg"},
          {"kind": "meta", "id": "manualDietDays", "date": None, "payload": ["2026-11-25"]}]
    r = client.post("/v1/health/ops", json=ops(clear=["meals"], upsert=up), headers=h(user))
    assert r.status_code == 200, r.json()
    kinds = {(x.kind, x.id): x.payload for x in store.load(user, "health")}
    assert not any(k == "meals" for k, _ in kinds) and kinds[("meta", "unit")] == "kg"


def test_mind_ops(client, store, user):  # noqa: F811
    mood = {"id": "calm", "symbol": "◡", "name": "平静", "order": 0, "hidden": False, "builtIn": True}
    r = client.post("/v1/mind/ops", json=ops(upsert=[{"kind": "moods", "id": "calm", "date": None, "payload": mood}]), headers=h(user))
    assert r.status_code == 200, r.json()
    assert client.get("/v1/mind/rows", headers=h(user)).json()[0]["payload"] == mood


def test_rows_the_backend_cannot_read_are_refused(client, store, user):  # noqa: F811
    cases = [
        ("health", ops(upsert=[{"kind": "sessions", "id": "s1", "date": None, "payload": {"id": "s1"}}]), "Health 数据读不出来（sessions/s1）"),
        ("health", ops(upsert=[{"kind": "meta", "id": "mealTypes", "date": None, "payload": "x"}]), "Health 数据读不出来（meta/mealTypes）"),
        ("health", ops(upsert=[{"kind": "nope", "id": "1", "date": None, "payload": {}}]), "不认识的数据类型：nope"),
        ("health", ops(clear=["nope"]), "不认识的数据类型：nope"),
        ("mind", ops(upsert=[{"kind": "sessions", "id": "s_x", "date": None, "payload": SESSION}]), "不认识的数据类型：sessions"),
        ("mind", ops(upsert=[{"kind": "moods", "id": "m", "date": None, "payload": {"id": "m"}}]), "一念数据读不出来（moods/m）"),
    ]
    for module, body, msg in cases:
        r = client.post(f"/v1/{module}/ops", json=body, headers=h(user))
        assert r.status_code == 422 and r.json() == {"error": "invalid_input", "message": msg}, (body, r.json())
    assert store.load(user, "health") == [] and store.load(user, "mind") == []
    r = client.post("/v1/health/ops", json=ops(upsert=[{"kind": "sessions", "id": "", "date": None, "payload": SESSION}]), headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"
    for r in (client.post("/v1/finance/ops", json=ops(), headers=h(user)), client.get("/v1/finance/rows", headers=h(user))):
        assert r.status_code == 422 and r.json()["error"] == "invalid_input"            # only health and mind


def test_rows_need_login_and_stay_per_user(client, store, user, db):  # noqa: F811
    seed(store, user, "mind")
    assert client.get("/v1/mind/rows").status_code == 401
    assert client.post("/v1/mind/ops", json=ops()).status_code == 401
    other = "00000000-0000-0000-0000-000000000001"
    db.execute("insert into auth.users (id, email) values (%s, 'o@example.com')", (other,))
    assert client.get("/v1/mind/rows", headers=h(other)).json() == []
    assert json.dumps(client.post("/v1/mind/ops", json=ops(clear=["entries"]), headers=h(other)).json())   # clears only theirs
    assert any(r.kind == "entries" for r in store.load(user, "mind"))


def test_display_units(client, store, user):  # noqa: F811
    r = client.put("/v1/health/settings", json={"unit": "lb"}, headers=h(user))
    assert r.status_code == 200, r.json()
    r = client.put("/v1/health/settings", json={"runUnit": "mph"}, headers=h(user))
    assert {(x.kind, x.id): x.payload for x in store.load(user, "health")} == {("meta", "unit"): "lb", ("meta", "runUnit"): "mph"}
    r = client.put("/v1/health/settings", json={"unit": "stone"}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"


def test_clear_health(client, store, user):  # noqa: F811
    """Home → Health 🗑 Clear: what will go (counts), then everything but the display units."""
    seed(store, user, "health")
    client.put("/v1/health/settings", json={"unit": "lb"}, headers=h(user, "u1"))
    s = client.get("/v1/health/clear", headers=h(user)).json()["summary"]
    assert s.startswith("训练 ") and "动作 " in s and "食材 " in s
    r = client.post("/v1/health/clear", headers=h(user, "c1"))
    assert r.status_code == 200, r.json()
    assert {(x.kind, x.id) for x in store.load(user, "health")} == {("meta", "unit")}
    assert client.get("/v1/health/clear", headers=h(user)).json() == {"summary": None}


def test_clear_summary_text():
    from prp_backend.api_rows import clear_summary
    from prp_backend.health.state import HealthState
    assert clear_summary(HealthState()) is None
