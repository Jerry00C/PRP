"""Training: ▶ start (prefilled drafts back), 完成 (the App sends its drafts), 改记录, 删除记录, yoga 记录, saving the
record as a variant, and saved trainings (session templates). The timer and the drafts while training stay in the App."""
import pytest

from test_api_write import client, h, seed, state, store  # noqa: F401  (fixtures)


@pytest.fixture()
def seeded(client, store, user):  # noqa: F811
    seed(store, user, "health")
    return client


def ok(r):
    assert r.status_code == 200, r.json()
    return r.json()


def refused(r, msg):
    assert r.status_code == 422 and r.json() == {"error": "refused", "message": msg}, r.json()


def by_id(st, kind, id):
    return next((x for x in st["state"][kind] if x["id"] == id), None)


def start_and_finish(c, user):
    r = ok(c.post("/v1/health/sessions/s_1125_1/start", headers=h(user)))["result"]
    assert r["pages"] == ["s_1125_1_w0", "s_1125_1_w1", "s_1125_1_w2"]
    drafts = r["drafts"]
    for d in drafts["s_1125_1_w0"]:
        for x in d["strength"]["sets"]:
            x["done"] = True
    drafts["s_1125_1_w1"] = []                                     # nothing done → skipped
    for d in drafts["s_1125_1_w2"]:
        d["strength"]["sets"][0]["done"] = True
    body = {"drafts": drafts, "skipReasons": {"s_1125_1_w1": "No time"}, "feel": "steady", "seconds": 1800}
    return ok(c.post("/v1/health/sessions/s_1125_1/finish", json=body, headers=h(user)))


def test_start_then_finish(seeded, user):
    r = start_and_finish(seeded, user)
    assert "完成 · 2 项 · 跳过 1" in r["result"]["toast"] and r["result"]["prs"] == []
    st = state(seeded, user)
    s = by_id(st, "sessions", "s_1125_1")
    assert (s["status"], s["activeSec"], s["feel"], s["finishedAt"]) == ("done", 1800, "steady", "2026-11-25T09:53:20+09:00")
    w0, w1 = by_id(st, "workouts", "s_1125_1_w0"), by_id(st, "workouts", "s_1125_1_w1")
    assert w0["status"] == "done" and len(w0["actual"][0]["sets"]) == 3
    assert (w1["status"], w1["skipReason"]) == ("skipped", "No time")


def test_start_and_finish_refusals(seeded, user):
    refused(seeded.post("/v1/health/sessions/s_1125_0/start", headers=h(user)), "瑜伽不用开始，做完直接记录")
    refused(seeded.post("/v1/health/sessions/s_1125_1/finish", json={"drafts": {}, "seconds": 0}, headers=h(user)), "这次训练没有在进行")
    ok(seeded.post("/v1/health/sessions/s_1125_1/start", headers=h(user)))
    assert by_id(state(seeded, user), "sessions", "s_1125_1")["status"] == "inProgress"
    refused(seeded.post("/v1/health/sessions/s_1126_1/start", headers=h(user)), "请先完成或退出当前训练")
    bad = {"drafts": {"s_1125_1_w0": [{"swim": {}}]}, "seconds": 0}
    r = seeded.post("/v1/health/sessions/s_1125_1/finish", json=bad, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"
    r = seeded.post("/v1/health/sessions/s_1125_1/finish", json={"drafts": {}, "seconds": -1}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"


def test_edit_and_delete_a_record(seeded, user):
    start_and_finish(seeded, user)
    d = ok(seeded.get("/v1/health/sessions/s_1125_1/record", headers=h(user)))
    assert d["sessionId"] == "s_1125_1" and d["items"][0]["workoutId"] == "s_1125_1_w0"
    rows = d["items"][0]["parts"][0]["rows"]
    d2 = ok(seeded.post("/v1/health/sessions/s_1125_1/record/add-set", json={"draft": d, "item": 0, "part": 0}, headers=h(user)))
    assert len(d2["items"][0]["parts"][0]["rows"]) == len(rows) + 1
    d2["items"][0]["parts"][0]["rows"][0]["reps"] = "4"
    d2["minutes"] = "35"
    ok(seeded.put("/v1/health/sessions/s_1125_1/record", json=d2, headers=h(user)))
    st = state(seeded, user)
    assert by_id(st, "sessions", "s_1125_1")["activeSec"] == 2100
    sets = by_id(st, "workouts", "s_1125_1_w0")["actual"][0]["sets"]
    assert len(sets) == 4 and sets[0]["reps"] == 4
    r = seeded.put("/v1/health/sessions/s_1126_1/record", json=d2, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"     # body's sessionId ≠ path
    assert seeded.get("/v1/health/sessions/s_1126_1/record", headers=h(user)).status_code == 404   # not done yet
    ok(seeded.delete("/v1/health/sessions/s_1125_1/record", headers=h(user)))
    st = state(seeded, user)
    assert by_id(st, "sessions", "s_1125_1")["status"] == "planned"
    assert all(by_id(st, "workouts", f"s_1125_1_w{i}")["status"] == "planned" for i in range(3))


def test_yoga_record(seeded, user):
    ok(seeded.post("/v1/health/sessions/s_1125_0/yoga", json={"completed": True, "feel": "easy", "note": " 舒服 "}, headers=h(user)))
    s = by_id(state(seeded, user), "sessions", "s_1125_0")
    assert (s["status"], s["completed"], s["feel"], s["note"]) == ("done", True, "easy", "舒服") and s["activeSec"]
    refused(seeded.post("/v1/health/sessions/s_1126_0/yoga", json={"completed": True}, headers=h(user)), "还没到这一天，不能记录")
    refused(seeded.post("/v1/health/sessions/s_1125_1/yoga", json={"completed": True}, headers=h(user)), "找不到这次瑜伽")


def test_save_the_record_as_a_variant(seeded, user):
    start_and_finish(seeded, user)
    d = ok(seeded.get("/v1/health/workouts/s_1125_1_w0/save-variant?exerciseId=ex_bench_3x5", headers=h(user)))
    assert d["exerciseId"] == "ex_bench_3x5" and d["asNew"] is True and d["name"] == "3×5 @ RIR 3 · 11/25"
    assert d["form"]["kind"] == "setsReps" and d["form"]["sets"] == 3 and d["plannedUses"] >= 0
    body = {k: d[k] for k in ("exerciseId", "asNew", "name", "form")}
    r = ok(seeded.post("/v1/health/variants/from-record", json=body, headers=h(user)))
    new = r["result"]["exerciseId"]
    assert new != "ex_bench_3x5" and by_id(state(seeded, user), "exercises", new)["categoryId"] == "cat_bench"
    r = ok(seeded.post("/v1/health/variants/from-record", json={**body, "asNew": False, "name": "Bench 3×5"}, headers=h(user)))
    assert r["result"]["exerciseId"] == "ex_bench_3x5"
    assert by_id(state(seeded, user), "exercises", "ex_bench_3x5")["name"] == "Bench 3×5"
    assert seeded.get("/v1/health/workouts/nope/save-variant?exerciseId=ex_bench_3x5", headers=h(user)).status_code == 404


def test_session_templates(seeded, user):
    d = ok(seeded.get("/v1/health/session-templates/draft?session=s_1126_1&replace=ex_squat_3x5:ex_g_sr", headers=h(user)))
    assert d["type"] == "weight" and d["items"][0] == {"exerciseId": "ex_g_sr", "supersetId": None} and d["id"] is None
    r = ok(seeded.post("/v1/health/session-templates", json={**d, "name": "腿日"}, headers=h(user)))
    tid = r["result"]["templateId"]
    t = ok(seeded.get(f"/v1/health/session-templates/{tid}", headers=h(user)))
    assert (t["id"], t["name"], len(t["items"])) == (tid, "腿日", 3)
    ok(seeded.post("/v1/health/session-templates", json={**t, "name": "腿日 A"}, headers=h(user)))       # same id → changed
    assert [x["name"] for x in state(seeded, user)["state"]["sessionTemplates"] if x["id"] == tid] == ["腿日 A"]
    r = ok(seeded.post(f"/v1/health/session-templates/{tid}/apply", json={"date": "2026-11-30"}, headers=h(user)))
    st = state(seeded, user)
    s = by_id(st, "sessions", r["result"]["sessionId"])
    assert s["date"] == "2026-11-30" and sum(1 for w in st["state"]["workouts"] if w["sessionId"] == s["id"]) == 3
    assert by_id(st, "sessionTemplates", tid)["uses"] == 1
    refused(seeded.post("/v1/health/session-templates", json={**d, "name": " "}, headers=h(user)), "请输入名字")
    refused(seeded.post("/v1/health/session-templates/nope/apply", json={"date": "2026-11-30"}, headers=h(user)), "找不到保存的训练")
    ok(seeded.delete(f"/v1/health/session-templates/{tid}", headers=h(user)))
    assert by_id(state(seeded, user), "sessionTemplates", tid) is None
    assert seeded.get(f"/v1/health/session-templates/{tid}", headers=h(user)).status_code == 404
    r = seeded.get("/v1/health/session-templates/draft?session=s_1126_1&replace=bad", headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"


def test_open_a_saved_diet_plan(seeded, user):
    for kind in ("mealTemplates", "dayTemplates", "weekTemplates"):
        t = state(seeded, user)["state"][kind][0]
        d = ok(seeded.get(f"/v1/health/diet-templates/{t['id']}", headers=h(user)))
        assert d["id"] == t["id"] and d["name"] == t["name"] and d["kind"] == kind.removesuffix("Templates")
    assert seeded.get("/v1/health/diet-templates/nope", headers=h(user)).status_code == 404


def test_session_editor_draft(seeded, user):
    """「编辑训练」 opens with the session as the page shows it; sent back unchanged it saves."""
    d = ok(seeded.get("/v1/health/sessions/s_1125_1/draft", headers=h(user)))
    assert d["id"] == "s_1125_1" and d["type"] == "weight"
    assert [i["id"] for i in d["items"]] == ["s_1125_1_w0", "s_1125_1_w1", "s_1125_1_w2"]
    assert all(i["exerciseId"] or i["supersetId"] for i in d["items"])
    body = {k: v for k, v in d.items() if k != "id"}
    ok(seeded.put("/v1/health/sessions/s_1125_1", json=body, headers=h(user)))
    r = seeded.get("/v1/health/sessions/nope/draft", headers=h(user))
    assert r.status_code == 404 and r.json()["message"] == "找不到这次训练"
