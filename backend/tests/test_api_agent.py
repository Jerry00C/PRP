"""AI 提议 → 用户确认. An AI signs in with an agent token: it can call the read routes it needs and *propose* writes, never
write. Proposals wait per area (train / diet / target / mind); the App shows each area as one change (all its proposals
replayed in order on the current data) and the user approves or rejects the whole area. Approving checks the preview
the user saw is still what would be written (else 409 with the new preview), then writes it as one change set.
Proposal rows are never deleted, only marked."""
import pytest
from fastapi.testclient import TestClient

from test_api_write import client, h, log, seed, store  # noqa: F401  (fixtures)

DINNER = "2026-11-26:dinner"


def items(store, uid, kind, id, module="health"):  # noqa: F811
    return next((r.payload for r in store.load(uid, module) if (r.kind, r.id) == (kind, id)), None)


def token(client, uid, name="Claude"):  # noqa: F811
    r = client.post("/v1/agent-tokens", json={"name": name}, headers=h(uid))
    assert r.status_code == 200, r.json()
    return r.json()


def agent(tok, key=None):
    out = {"Authorization": f"Bearer {tok}"}
    if key:
        out["Idempotency-Key"] = key
    return out


def propose(client, tok, method, path, body=None, note="", key=None, status=200):  # noqa: F811
    r = client.post("/v1/proposals", json={"method": method, "path": path, "body": body, "note": note},
                    headers=agent(tok, key))
    assert r.status_code == status, r.json()
    return r.json()


def pending(client, uid):  # noqa: F811
    r = client.get("/v1/proposals", headers=h(uid))
    assert r.status_code == 200, r.json()
    return {a["area"]: a for a in r.json()["areas"]}


def proposals(db, uid):
    return db.execute("select area, status, path, note, message, reason, commit_id from public.agent_proposals "
                      "where user_id = %s order by seq", (uid,)).fetchall()


@pytest.fixture()
def seeded(store, user):  # noqa: F811
    seed(store, user, "health")
    seed(store, user, "mind")
    return user


# MARK: agent tokens

def test_agent_token_reads_only_what_it_needs(client, store, seeded, db):  # noqa: F811
    t = token(client, seeded)
    assert t["token"].startswith("prp_agent_") and t["name"] == "Claude"
    listed = client.get("/v1/agent-tokens", headers=h(seeded)).json()
    assert [x["id"] for x in listed["tokens"]] == [t["id"]] and "token" not in listed["tokens"][0]
    stored = db.execute("select token_hash from public.agent_tokens where id = %s", (t["id"],)).fetchone()[0]
    assert t["token"] not in stored                                                    # only the hash is kept

    tok = t["token"]
    for path in ("/v1/health/pages/diet", "/v1/health/pages/train", "/v1/health/days/2026-11-26/diet", "/v1/health/foods",
                 "/v1/health/library", "/v1/mind/screen", "/v1/health/history/training", "/v1/proposals"):
        assert client.get(path, headers=agent(tok)).status_code == 200, path
    for method, path in (("GET", "/v1/health/state"), ("GET", "/v1/health/rows"), ("POST", f"/v1/health/meals/{DINNER}/skip"),
                         ("POST", "/v1/health/clear"), ("GET", "/v1/health/export"), ("POST", "/v1/agent-tokens"),
                         ("POST", "/v1/proposals/areas/diet/approve"), ("POST", "/v1/proposals/areas/diet/reject")):
        r = client.request(method, path, json={}, headers=agent(tok))
        assert r.status_code == 403 and r.json()["error"] == "agent_not_allowed", (method, path, r.json())
    assert items(store, seeded, "meals", DINNER)["status"] == "planned"

    assert client.delete(f"/v1/agent-tokens/{t['id']}", headers=h(seeded)).status_code == 200
    assert client.get("/v1/health/pages/diet", headers=agent(tok)).status_code == 401
    assert client.get("/v1/agent-tokens", headers=h(seeded)).json()["tokens"][0]["revokedAt"] is not None
    assert client.get("/v1/health/pages/diet", headers=agent("prp_agent_nope")).status_code == 401


# MARK: proposing never writes

def test_a_proposal_changes_nothing(client, store, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    before, n = store.load(seeded, "health"), len(log(db, seeded))
    r = propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "beef", "to": "chicken"},
                note="晚餐不吃牛肉")
    assert r["proposal"]["area"] == "diet" and r["proposal"]["status"] == "pending"
    assert r["result"] is None and r["changes"]["upsert"][0]["id"] == DINNER       # what the write would do
    assert store.load(seeded, "health") == before and len(log(db, seeded)) == n
    assert proposals(db, seeded) == [("diet", "pending", f"/v1/health/meals/{DINNER}/replace-ingredient", "晚餐不吃牛肉",
                                      None, None, None)]


def test_only_the_listed_writes_can_be_proposed(client, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    for method, path in (("POST", "/v1/health/clear"), ("POST", "/v1/health/ops"), ("DELETE", f"/v1/health/meals/{DINNER}"),
                         ("POST", "/v1/health/import"), ("DELETE", "/v1/mind/entries/x"), ("GET", "/v1/health/foods"),
                         ("POST", "/v1/health/sessions/s_1126_1/start"), ("POST", "/v1/health/nope")):
        r = propose(client, tok, method, path, {}, status=422)
        assert r["error"] == "not_proposable", (method, path, r)
    assert proposals(db, seeded) == []


def test_a_refused_proposal_is_kept_but_not_shown(client, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    r = propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "tofu", "to": "chicken"}, status=422)
    assert r == {"error": "refused", "message": "这一餐里没有这个食材：tofu"}
    r = propose(client, tok, "PUT", "/v1/health/targets/total", {"kcal": "x"}, status=422)
    assert r["error"] == "invalid_input"
    assert [(a, s, m) for a, s, _, _, m, _, _ in proposals(db, seeded)] == [
        ("diet", "refused", "这一餐里没有这个食材：tofu"), ("target", "refused", "请求内容不对")]
    assert pending(client, seeded) == {}


def test_same_idempotency_key_proposes_once(client, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    a = propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": True}, key="k1")
    b = propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": True}, key="k1")
    assert a["proposal"]["id"] == b["proposal"]["id"] and len(proposals(db, seeded)) == 1


# MARK: one area = one change

def test_proposals_of_an_area_stack_into_one_change(client, store, seeded):  # noqa: F811
    tok = token(client, seeded)["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "beef", "to": "chicken"}, note="换鸡胸")
    # only possible on top of the first proposal: the meal has no chicken yet
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "chicken", "to": "egg", "qty": 3}, note="换鸡蛋")
    propose(client, tok, "PUT", "/v1/health/targets/total", {"kcal": 2200, "protein": 160, "carb": 220, "fat": 70}, note="减脂")

    areas = pending(client, seeded)
    assert set(areas) == {"diet", "target"}
    diet = areas["diet"]
    assert diet["title"] == "饮食" and [p["note"] for p in diet["proposals"]] == ["换鸡胸", "换鸡蛋"]
    assert all(p["ok"] for p in diet["proposals"])
    [c] = diet["changes"]                                                             # two proposals, one meal changed
    assert (c["kind"], c["id"], c["action"], c["kindName"]) == ("meals", DINNER, "change", "餐")
    assert [i["ingredientId"] for i in c["after"]["items"]][0] == "egg"
    assert [i["ingredientId"] for i in c["before"]["items"]][0] == "beef"
    assert diet["token"] and diet["token"] != areas["target"]["token"]
    assert items(store, seeded, "meals", DINNER)["items"][0]["ingredientId"] == "beef"   # still nothing written


def test_approve_writes_the_area_as_one_change_set(client, store, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "beef", "to": "chicken"})
    propose(client, tok, "POST", "/v1/health/meals/2026-11-26:lunch/skip", {"skipped": True})
    propose(client, tok, "PUT", "/v1/health/targets/total", {"kcal": 2200, "protein": 160, "carb": 220, "fat": 70})
    n = len(log(db, seeded))

    t = pending(client, seeded)["diet"]["token"]
    r = client.post("/v1/proposals/areas/diet/approve", json={"token": t}, headers=h(seeded))
    assert r.status_code == 200, r.json()
    assert r.json()["approved"] == 2 and r.json()["failed"] == 0
    assert items(store, seeded, "meals", DINNER)["items"][0]["ingredientId"] == "chicken"
    assert items(store, seeded, "meals", "2026-11-26:lunch")["skipped"] is True
    commit = r.json()["commitId"]
    assert log(db, seeded)[n:] == [("ai", f"proposals:{commit}", "health")]           # one change set
    rows = proposals(db, seeded)
    assert [(a, s) for a, s, *_ in rows] == [("diet", "approved"), ("diet", "approved"), ("target", "pending")]
    assert {str(x[-1]) for x in rows[:2]} == {commit}
    assert set(pending(client, seeded)) == {"target"}
    assert items(store, seeded, "meta", "macroTarget")["macro"]["kcal"] != 2200       # the other area waits


def test_approve_after_the_data_changed_shows_the_new_preview(client, store, seeded):  # noqa: F811
    tok = token(client, seeded)["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "beef", "to": "chicken"})
    old = pending(client, seeded)["diet"]["token"]
    # the user changes the same meal in the App
    r = client.put(f"/v1/health/meals/{DINNER}", json={"items": [{"ingredientId": "beef", "qty": 300}, {"ingredientId": "rice", "qty": 100}]},
                   headers=h(seeded))
    assert r.status_code == 200, r.json()

    r = client.post("/v1/proposals/areas/diet/approve", json={"token": old}, headers=h(seeded))
    assert r.status_code == 409 and r.json()["error"] == "preview_changed"
    new = r.json()["area"]
    assert new["token"] != old and new["changes"][0]["before"]["items"][0]["qty"] == 300
    assert items(store, seeded, "meals", DINNER)["items"][0]["ingredientId"] == "beef"   # nothing written

    r = client.post("/v1/proposals/areas/diet/approve", json={"token": new["token"]}, headers=h(seeded))
    assert r.status_code == 200, r.json()
    assert items(store, seeded, "meals", DINNER)["items"] == [{"ingredientId": "chicken", "qty": 300}, {"ingredientId": "rice", "qty": 100}]


def test_a_proposal_that_no_longer_works_is_skipped_and_marked_failed(client, store, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "beef", "to": "chicken"}, note="a")
    propose(client, tok, "POST", "/v1/health/meals/2026-11-26:lunch/skip", {"skipped": True}, note="b")
    # the user removes beef from dinner in the App: the first proposal cannot run any more
    client.put(f"/v1/health/meals/{DINNER}", json={"items": [{"ingredientId": "rice", "qty": 100}]}, headers=h(seeded))

    diet = pending(client, seeded)["diet"]
    assert [(p["note"], p["ok"]) for p in diet["proposals"]] == [("a", False), ("b", True)]
    assert diet["proposals"][0]["message"] == "这一餐里没有这个食材：beef"
    assert [c["id"] for c in diet["changes"]] == ["2026-11-26:lunch"]

    r = client.post("/v1/proposals/areas/diet/approve", json={"token": diet["token"]}, headers=h(seeded))
    assert r.status_code == 200 and (r.json()["approved"], r.json()["failed"]) == (1, 1)
    assert [(n, s, m) for _, s, _, n, m, _, _ in proposals(db, seeded)] == [
        ("a", "failed", "这一餐里没有这个食材：beef"), ("b", "approved", None)]


def test_reject_marks_the_area_and_keeps_the_rows(client, store, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": True})
    propose(client, tok, "POST", "/v1/mind/entries", {"moodId": "calm", "text": "AI 记的"})
    before = store.load(seeded, "health")
    r = client.post("/v1/proposals/areas/diet/reject", json={"reason": "我晚饭要吃"}, headers=h(seeded))
    assert r.status_code == 200 and r.json()["rejected"] == 1
    assert store.load(seeded, "health") == before
    assert [(a, s, rs) for a, s, _, _, _, rs, _ in proposals(db, seeded)] == [("diet", "rejected", "我晚饭要吃"), ("mind", "pending", None)]
    assert set(pending(client, seeded)) == {"mind"}
    hist = client.get("/v1/proposals/history", headers=h(seeded)).json()["proposals"]
    assert [(p["area"], p["status"]) for p in hist] == [("mind", "pending"), ("diet", "rejected")]   # newest first


def test_new_records_keep_the_ids_the_ai_was_given(client, store, seeded):  # noqa: F811
    tok = token(client, seeded)["token"]
    s = propose(client, tok, "POST", "/v1/health/sessions", {"date": "2026-11-27", "type": "yoga", "title": "晨练", "plannedMin": 20})
    sid = s["result"]["sessionId"]
    # the next proposal uses that id; it works only because the area is replayed with the same ids
    propose(client, tok, "PUT", f"/v1/health/sessions/{sid}", {"date": "2026-11-27", "type": "yoga", "title": "晨练", "plannedMin": 30})
    e = propose(client, tok, "POST", "/v1/mind/entries", {"moodId": "calm", "text": "AI 记的"})
    areas = pending(client, seeded)
    assert client.post("/v1/proposals/areas/train/approve", json={"token": areas["train"]["token"]}, headers=h(seeded)).status_code == 200
    assert client.post("/v1/proposals/areas/mind/approve", json={"token": areas["mind"]["token"]}, headers=h(seeded)).status_code == 200
    assert items(store, seeded, "sessions", sid)["plannedMin"] == 30
    assert items(store, seeded, "entries", e["result"]["id"], "mind")["text"] == "AI 记的"


def test_areas_are_per_user_and_approve_needs_the_user(client, store, seeded, db, user):  # noqa: F811
    import uuid
    other = str(uuid.uuid4())
    db.execute("insert into auth.users (id, email) values (%s, 'o@example.com')", (other,))
    tok = token(client, seeded)["token"]
    propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": True})
    assert pending(client, other) == {}
    r = client.post("/v1/proposals/areas/diet/approve", json={"token": "x"}, headers=h(other))
    assert r.status_code == 404 and r.json()["error"] == "not_found"
    assert client.post("/v1/proposals/areas/nope/approve", json={"token": "x"}, headers=h(seeded)).status_code == 404
    assert client.get("/v1/proposals").status_code == 401


# MARK: found in review (2026-12-25)

def test_proposals_sent_at_the_same_time_all_arrive(client, store, seeded, db):  # noqa: F811
    """An AI planning a week sends several at once. A request must not hold one database connection while it waits for
    a second one: with a full pool, every request waits for the others."""
    from concurrent.futures import ThreadPoolExecutor
    tok = token(client, seeded)["token"]
    store.pool.timeout = 5                                                             # fail soon instead of after 30 s
    c = TestClient(client.app, raise_server_exceptions=False)

    def send(_):
        return c.post("/v1/proposals", json={"method": "POST", "path": f"/v1/health/meals/{DINNER}/skip", "body": {"skipped": True}},
                      headers=agent(tok)).status_code
    with ThreadPoolExecutor(8) as ex:
        assert list(ex.map(send, range(8))) == [200] * 8
    assert len(proposals(db, seeded)) == 8


def test_repeating_a_refused_proposal_is_refused_again(client, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    path, body = f"/v1/health/meals/{DINNER}/replace-ingredient", {"from": "tofu", "to": "chicken"}
    first = propose(client, tok, "POST", path, body, key="k1", status=422)
    assert propose(client, tok, "POST", path, body, key="k1", status=422) == first
    assert len(proposals(db, seeded)) == 1


def test_an_idempotency_key_belongs_to_one_proposal(client, seeded, db):  # noqa: F811
    tok = token(client, seeded)["token"]
    path = f"/v1/health/meals/{DINNER}/replace-ingredient"
    propose(client, tok, "POST", path, {"from": "beef", "to": "chicken"}, key="k1")
    r = propose(client, tok, "POST", path, {"from": "beef", "to": "egg", "qty": 3}, key="k1", status=422)   # another body
    assert r["error"] == "idempotency_key_reused"
    r = propose(client, tok, "POST", f"/v1/health/meals/{DINNER}/skip", {"skipped": True}, key="k1", status=422)
    assert r["error"] == "idempotency_key_reused"
    assert len(proposals(db, seeded)) == 1


def test_revoking_an_unknown_token_is_not_found(client, seeded):  # noqa: F811
    c = TestClient(client.app, raise_server_exceptions=False)
    for id in ("nope", "00000000-0000-0000-0000-000000000000"):
        r = c.delete(f"/v1/agent-tokens/{id}", headers=h(seeded))
        assert r.status_code == 404 and r.json()["error"] == "not_found", id
