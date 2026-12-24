"""The write API: every write is named by intent, takes an Idempotency-Key, `expect` versions (409 on a change),
`?dryRun=true` (preview, nothing saved), records who did it, and refuses with {error, message 中文}."""
import itertools
import json
import uuid
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from prp_backend.api import create_app
from prp_backend.auth import Verifier
from prp_backend.rows import Ops, Row
from prp_backend.store import Store
from test_api import ISS, KEY, bearer

GOLDEN = json.loads((Path(__file__).parent / "golden" / "rows.json").read_text())
SEED = Path(__file__).resolve().parents[2] / "docs" / "seed"
NOW = 1_795_568_000.0  # 2026-11-25 09:53:20 Tokyo; 「明天」 = 2026-11-26


@pytest.fixture()
def store(pg_uri):
    s = Store(pg_uri)
    yield s
    s.close()


@pytest.fixture()
def client(store):
    n = itertools.count(1)
    app = create_app(store=store, verifier=Verifier(issuer=ISS, key_for=lambda kid: KEY.public_key()),
                     clock=lambda: NOW, new_id=lambda kind: f"{kind}_new{next(n)}")
    return TestClient(app)


def seed(store, uid, module):
    o = Ops()
    for r in GOLDEN:
        if r["module"] == module:
            o.put(Row(r["kind"], r["id"], r["date"], r["payload"]))
    store.apply(uid, module, o, actor="user")


def h(uid, key=None, **extra):
    out = bearer(uid)
    if key:
        out["Idempotency-Key"] = key
    out.update(extra)
    return out


def state(client, uid, module="health"):
    return client.get(f"/v1/{module}/state", headers=h(uid)).json()


def log(db, uid):
    return db.execute("select actor, request_id, module from public.change_log where user_id = %s order by id", (uid,)).fetchall()


# MARK: the acceptance scenario: 「把明天的训练改成 30 分钟，晚餐换成不含牛肉的」

def test_tomorrows_training_to_30_minutes_and_dinner_without_beef(client, store, user, db):
    seed(store, user, "health")
    tomorrow = [s for s in state(client, user)["state"]["sessions"] if s["date"] == "2026-11-26" and s["type"] != "yoga"]
    assert [s["id"] for s in tomorrow] == ["s_1126_1"]

    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30}, headers=h(user, "a1", **{"X-PRP-Actor": "ai"}))
    assert r.status_code == 200, r.json()
    assert r.json()["versions"] == {"sessions/s_1126_1": 2}

    r = client.post("/v1/health/meals/2026-11-26:dinner/replace-ingredient", json={"from": "beef", "to": "chicken"},
                    headers=h(user, "a2", **{"X-PRP-Actor": "ai"}))
    assert r.status_code == 200, r.json()

    st = state(client, user)["state"]
    s = next(x for x in st["sessions"] if x["id"] == "s_1126_1")
    assert s["plannedMin"] == 30 and s["editedManually"] is True and s["title"] == "Legs"
    dinner = next(m for m in st["meals"] if m["id"] == "2026-11-26:dinner")
    assert dinner["items"] == [{"ingredientId": "chicken", "qty": 250}, {"ingredientId": "rice", "qty": 133},
                               {"ingredientId": "veg", "qty": None}]
    assert "2026-11-26" in st["manualDietDays"]
    assert log(db, user)[-2:] == [("ai", "a1", "health"), ("ai", "a2", "health")]


# MARK: the write contract

def test_dry_run_previews_without_saving(client, store, user, db):
    seed(store, user, "health")
    n = len(log(db, user))
    r = client.post("/v1/health/sessions/s_1126_1/duration?dryRun=true", json={"minutes": 30}, headers=h(user, "k"))
    body = r.json()
    assert r.status_code == 200 and body["dryRun"] is True
    assert body["before"][0]["payload"]["plannedMin"] == 60
    assert body["changes"]["upsert"][0]["payload"]["plannedMin"] == 30
    assert next(x for x in state(client, user)["state"]["sessions"] if x["id"] == "s_1126_1")["plannedMin"] == 60
    assert len(log(db, user)) == n


def test_same_key_runs_once(client, store, user):
    seed(store, user, "health")
    a = client.post("/v1/health/meals/2026-11-26:dinner/replace-ingredient", json={"from": "beef", "to": "chicken"}, headers=h(user, "k"))
    b = client.post("/v1/health/meals/2026-11-26:dinner/replace-ingredient", json={"from": "beef", "to": "chicken"}, headers=h(user, "k"))
    assert a.status_code == b.status_code == 200
    assert b.json()["replayed"] is True and {**b.json(), "replayed": False} == a.json()
    c = client.post("/v1/health/meals/2026-11-26:dinner/replace-ingredient", json={"from": "beef", "to": "chicken"}, headers=h(user))
    assert c.status_code == 422 and c.json()["error"] == "refused"           # without a key it runs again: no beef left


def test_same_key_for_another_request_is_refused(client, store, user):
    seed(store, user, "health")
    client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30}, headers=h(user, "k"))
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 40}, headers=h(user, "k"))
    assert r.status_code == 422 and r.json()["error"] == "idempotency_key_reused"


def test_expect_guards_against_a_change_in_between(client, store, user):
    seed(store, user, "health")
    v = state(client, user)["versions"]["sessions/s_1126_1"]
    client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 45}, headers=h(user))
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30, "expect": {"sessions/s_1126_1": v}}, headers=h(user))
    assert r.status_code == 409
    assert r.json() == {"error": "conflict", "message": "这条记录已经被修改过，请重新读取后再改", "rows": ["sessions/s_1126_1"]}
    assert next(x for x in state(client, user)["state"]["sessions"] if x["id"] == "s_1126_1")["plannedMin"] == 45
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30, "expect": {"sessions/s_1126_1": v + 1}}, headers=h(user))
    assert r.status_code == 200


def test_bad_expect_key_and_time_zone(client, store, user):
    seed(store, user, "health")
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30, "expect": {"nokind": 1}}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30}, headers=h(user, **{"X-Time-Zone": "Mars/Base"}))
    assert r.status_code == 422 and r.json() == {"error": "invalid_input", "message": "X-Time-Zone 不是有效的时区（例如 Asia/Tokyo）"}
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30}, headers=h(user, **{"X-PRP-Actor": "admin"}))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"


def test_rule_refusals_use_the_error_shape(client, store, user):
    seed(store, user, "health")
    for path, body, msg in [
        ("/v1/health/sessions/s_g_w/duration", {"minutes": 30}, "只能修改还没开始的训练"),
        ("/v1/health/sessions/nope/duration", {"minutes": 30}, "找不到这次训练"),
        ("/v1/health/meals/2026-11-26:dinner/replace-ingredient", {"from": "egg", "to": "chicken"}, "这一餐里没有这个食材：egg"),
        ("/v1/health/meals/2026-11-26:dinner/replace-ingredient", {"from": "beef", "to": "nope"}, "找不到这个食材：nope"),
        ("/v1/health/meals/2026-11-26:dinner/replace-ingredient", {"from": "beef", "to": "egg"}, "单位不同（g → 个），请给出新的数量"),
        ("/v1/health/meals/2026-11-27:lunch/log", {}, "还没到这一天，可以先编辑草稿"),
    ]:
        r = client.post(path, json=body, headers=h(user))
        assert r.status_code == 422 and r.json() == {"error": "refused", "message": msg}, (path, r.json())
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 0}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"


def test_writes_need_login_and_touch_only_the_users_data(client, store, user, db):
    seed(store, user, "health")
    assert client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30}).status_code == 401
    other = str(uuid.uuid4())
    db.execute("insert into auth.users (id) values (%s)", (other,))
    r = client.post("/v1/health/sessions/s_1126_1/duration", json={"minutes": 30}, headers=h(other))
    assert r.status_code == 422 and r.json()["message"] == "找不到这次训练"


# MARK: health

def test_session_create_edit_delete(client, store, user):
    seed(store, user, "health")
    draft = {"date": "2026-11-30", "type": "weight", "title": "推", "plannedStart": "18:00", "plannedMin": "45",
             "items": [{"exerciseId": "ex_bench_3x5"}, {"supersetId": "ss_fly_scap"}]}
    r = client.post("/v1/health/sessions", json=draft, headers=h(user))
    assert r.status_code == 200, r.json()
    sid = r.json()["result"]["sessionId"]
    st = state(client, user)["state"]
    assert next(s for s in st["sessions"] if s["id"] == sid)["title"] == "推"
    ws = sorted((w for w in st["workouts"] if w["sessionId"] == sid), key=lambda w: w["order"])
    assert [(w.get("exerciseId"), w.get("supersetExerciseId")) for w in ws] == [("ex_bench_3x5", None), (None, "ss_fly_scap")]
    r = client.put(f"/v1/health/sessions/{sid}", json={**draft, "title": "推 2", "items": [{"id": ws[1]["id"], "supersetId": "ss_fly_scap"}]},
                   headers=h(user))
    assert r.status_code == 200, r.json()
    st = state(client, user)["state"]
    assert [w["id"] for w in st["workouts"] if w["sessionId"] == sid] == [ws[1]["id"]]
    assert client.delete(f"/v1/health/sessions/{sid}", headers=h(user)).status_code == 200
    st = state(client, user)["state"]
    assert all(s["id"] != sid for s in st["sessions"]) and all(w["sessionId"] != sid for w in st["workouts"])


def test_meal_save_log_undo_skip(client, store, user):
    seed(store, user, "health")
    mid = "2026-11-25:lunch"
    r = client.put(f"/v1/health/meals/{mid}", json={"items": [{"ingredientId": "rice", "qty": 150}, {"ingredientId": "veg", "qty": None}]},
                   headers=h(user))
    assert r.status_code == 200, r.json()
    assert client.post(f"/v1/health/meals/{mid}/log", json={}, headers=h(user)).status_code == 200
    m = next(x for x in state(client, user)["state"]["meals"] if x["id"] == mid)
    assert m["status"] == "logged" and m["logged"]["loggedAt"] == "2026-11-25T09:53:20+09:00"
    assert client.post(f"/v1/health/meals/{mid}/undo", json={}, headers=h(user)).status_code == 200
    assert "logged" not in next(x for x in state(client, user)["state"]["meals"] if x["id"] == mid)
    for want in (True, True, False):
        assert client.post(f"/v1/health/meals/{mid}/skip", json={"skipped": want}, headers=h(user)).status_code == 200
        assert (next(x for x in state(client, user)["state"]["meals"] if x["id"] == mid).get("skipped") is True) == want


def test_import_preview_then_import_and_export(client, store, user):
    lib = (SEED / "PRP_library.json").read_text()
    r = client.post("/v1/health/import?dryRun=true", json={"file": lib}, headers=h(user))
    assert r.status_code == 200, r.json()
    p = r.json()["result"]["preview"]
    assert p["type"] == "prp_library" and p["total"] > 0 and r.json()["dryRun"] is True
    d = p["diff"]                                       # names for the preview card, counts for the confirm text
    assert len(d["exercises"]["addedNames"]) == len(d["exercises"]["added"]) > 0 and all(d["exercises"]["addedNames"])
    assert d["addedCount"] == sum(len(d[k]["added"]) for k in ("categories", "exercises", "supersets", "ingredients"))
    assert d["conflictCount"] == 0
    assert state(client, user)["state"]["exercises"] == []
    r = client.post("/v1/health/import", json={"file": lib}, headers=h(user))
    assert r.status_code == 200 and len(state(client, user)["state"]["exercises"]) == len(p["diff"]["exercises"]["added"])
    r = client.post("/v1/health/import", json={"file": "{}"}, headers=h(user))
    assert r.status_code == 422 and r.json() == {"error": "invalid_file", "message": "需要 schemaVersion: 5，type 为 prp_library 或 prp_plan",
                                                 "missing": [], "ids": []}
    seed(store, user, "health")
    r = client.get("/v1/health/export?from=2026-12-01&to=2026-12-02", headers=h(user))
    assert r.status_code == 200
    assert r.json()["fileName"] == "PRP_health_2026-12-01_2026-12-02.json"
    assert r.json()["file"]["type"] == "prp_records" and len(r.json()["file"]["sessions"]) == 2


# MARK: 一念

def test_mind_seed_entries_and_moods(client, user, db):
    assert client.post("/v1/mind/seed", json={}, headers=h(user)).json()["versions"]["moods/calm"] == 1
    assert client.post("/v1/mind/seed", json={}, headers=h(user)).json()["changes"]["upsert"] == []        # only once
    r = client.post("/v1/mind/entries", json={"moodId": "calm", "text": " 一行 "}, headers=h(user, "e1"))
    assert r.status_code == 200, r.json()
    eid = r.json()["result"]["id"]
    e = state(client, user, "mind")["state"]["entries"][0]
    assert e == {"id": eid, "moodId": "calm", "text": "一行", "timeZone": "Asia/Tokyo", "date": "2026-11-25", "at": NOW - 978307200}
    r = client.put(f"/v1/mind/entries/{eid}", json={"moodId": "low", "text": ""}, headers=h(user))
    e = state(client, user, "mind")["state"]["entries"][0]
    assert r.status_code == 200 and e["moodId"] == "low" and "text" not in e and e["at"] == NOW - 978307200
    r = client.post("/v1/mind/entries", json={"moodId": "calm", "at": "2026-11-25T23:00:00+09:00"}, headers=h(user))
    assert r.status_code == 422 and r.json() == {"error": "refused", "message": "时间不能晚于现在"}
    r = client.post("/v1/mind/entries", json={"moodId": "calm", "at": "2026-11-24T16:00:00-08:00"}, headers=h(user, **{"X-Time-Zone": "America/Los_Angeles"}))
    assert r.status_code == 200
    assert next(x for x in state(client, user, "mind")["state"]["entries"] if x["id"] == r.json()["result"]["id"])["date"] == "2026-11-24"
    assert client.delete(f"/v1/mind/entries/{eid}", headers=h(user)).status_code == 200
    assert all(x["id"] != eid for x in state(client, user, "mind")["state"]["entries"])

    r = client.post("/v1/mind/moods", json={"symbol": "🌱", "name": "新芽", "color": "moss"}, headers=h(user))
    mid = r.json()["result"]["id"]
    assert r.status_code == 200 and client.put(f"/v1/mind/moods/{mid}", json={"symbol": "🌿", "name": "嫩芽", "color": "pine"}, headers=h(user)).status_code == 200
    assert client.post(f"/v1/mind/moods/{mid}/hidden", json={"hidden": True}, headers=h(user)).status_code == 200
    ids = [m["id"] for m in state(client, user, "mind")["state"]["moods"]]
    assert client.put("/v1/mind/moods/order", json={"ids": ids[::-1]}, headers=h(user)).status_code == 200
    assert [m["id"] for m in state(client, user, "mind")["state"]["moods"]] == ids[::-1]
    r = client.delete("/v1/mind/moods/calm", headers=h(user))
    assert r.status_code == 422 and r.json()["message"] == "自带的心情不能删，只能隐藏"
    assert client.delete(f"/v1/mind/moods/{mid}", headers=h(user)).status_code == 200
    assert {m for (m,) in db.execute("select distinct module from public.change_log where user_id = %s", (user,))} == {"mind"}


def test_openapi_lists_the_write_endpoints(client):
    spec = client.get("/openapi.json").json()
    paths = spec["paths"]
    for p in ["/v1/health/sessions/{session_id}/duration", "/v1/health/meals/{meal_id}/replace-ingredient", "/v1/health/import",
              "/v1/health/export", "/v1/mind/entries", "/v1/mind/moods/order"]:
        assert p in paths, p
    op = paths["/v1/health/sessions/{session_id}/duration"]["post"]
    names = {p["name"] for p in op["parameters"]}
    assert {"dryRun", "Idempotency-Key", "X-Time-Zone", "X-PRP-Actor"} <= names
    assert op["summary"] and op["description"]
