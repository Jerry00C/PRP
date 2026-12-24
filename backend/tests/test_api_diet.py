"""Diet write routes beyond a single meal: 整天计划, 餐次, foods, targets, 一周热量 and saved diet plans. Each runs the
ported rule; the drafts the App edits come from GET routes and go back as they are."""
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


def test_arrange_and_delete_a_meal(seeded, user):
    ok(seeded.post("/v1/health/meals/arrange", json={"date": "2026-11-30", "session": "breakfast"}, headers=h(user)))
    m = next(x for x in state(seeded, user)["state"]["meals"] if x["id"] == "2026-11-30:breakfast")
    assert m["items"] == []
    ok(seeded.delete("/v1/health/meals/2026-11-30:breakfast", headers=h(user)))
    assert all(x["id"] != "2026-11-30:breakfast" for x in state(seeded, user)["state"]["meals"])


def test_day_plan_draft_save_and_clear(seeded, user):
    d = ok(seeded.get("/v1/health/days/2026-11-27/plan", headers=h(user)))
    assert d["date"] == "2026-11-27" and d["sections"][0]["rows"]
    r = seeded.put("/v1/health/days/2026-11-28/plan", json=d, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"            # the body's date must match the path
    d["sections"][0]["rows"] = [{"ingredientId": "egg", "text": "3"}]
    ok(seeded.put("/v1/health/days/2026-11-27/plan", json=d, headers=h(user)))
    m = next(x for x in state(seeded, user)["state"]["meals"] if x["id"] == d["sections"][0]["id"])
    assert m["items"] == [{"ingredientId": "egg", "qty": 3}]
    d["sections"][0]["rows"] = [{"ingredientId": "egg", "text": "1.5"}]
    assert seeded.put("/v1/health/days/2026-11-27/plan", json=d, headers=h(user)).status_code == 422
    ok(seeded.delete("/v1/health/days/2026-11-27/plan", headers=h(user)))
    assert not [x for x in state(seeded, user)["state"]["meals"] if x["date"] == "2026-11-27" and not x.get("logged")]


def test_meal_types(seeded, user):
    r = ok(seeded.post("/v1/health/meal-types", json={"name": "夜宵"}, headers=h(user)))
    mid = r["result"]["id"]
    ok(seeded.put(f"/v1/health/meal-types/{mid}", json={"name": "宵夜"}, headers=h(user)))
    ok(seeded.post(f"/v1/health/meal-types/{mid}/hidden", json={"hidden": True}, headers=h(user)))
    types = state(seeded, user)["state"]["mealTypes"]
    assert next(t for t in types if t["id"] == mid) == {**next(t for t in types if t["id"] == mid), "name": "宵夜", "hidden": True}
    ids = [t["id"] for t in sorted(types, key=lambda t: t["order"])]
    ok(seeded.put("/v1/health/meal-types/order", json={"ids": ids[::-1]}, headers=h(user)))
    assert [t["id"] for t in sorted(state(seeded, user)["state"]["mealTypes"], key=lambda t: t["order"])] == ids[::-1]
    ok(seeded.delete(f"/v1/health/meal-types/{mid}", headers=h(user)))
    refused(seeded.post("/v1/health/meal-types", json={"name": " "}, headers=h(user)), "请输入餐次名称")


def test_foods_and_targets(seeded, user):
    r = ok(seeded.post("/v1/health/foods", json={"name": "豆腐", "category": "food", "unit": "per100g", "protein": 8, "carb": 2,
                                                  "fat": 4.5}, headers=h(user)))
    fid = r["result"]["id"]
    g = next(x for x in state(seeded, user)["state"]["ingredients"] if x["id"] == fid)
    assert g["macro"]["kcal"] == 80.5
    ok(seeded.put(f"/v1/health/foods/{fid}", json={"name": "嫩豆腐", "category": "food", "unit": "per100g", "protein": 5, "carb": 2,
                                                    "fat": 3}, headers=h(user)))
    ok(seeded.delete(f"/v1/health/foods/{fid}", headers=h(user)))
    refused(seeded.delete("/v1/health/foods/beef", headers=h(user)), "内置食物仅供查看")
    ok(seeded.put("/v1/health/targets/total", json={"kcal": 1980, "protein": 160, "carb": 200, "fat": 60}, headers=h(user)))
    assert state(seeded, user)["state"]["macroTarget"]["macro"]["kcal"] == 1980
    ok(seeded.put("/v1/health/targets/days/2026-11-28", json={"kcal": 1800, "protein": 150, "carb": 150, "fat": 60, "note": "休息日"},
                  headers=h(user)))
    assert next(t for t in state(seeded, user)["state"]["dayTargets"] if t["date"] == "2026-11-28")["note"] == "休息日"
    ok(seeded.delete("/v1/health/targets/days/2026-11-28", headers=h(user)))
    assert all(t["date"] != "2026-11-28" for t in state(seeded, user)["state"]["dayTargets"])


def test_macro_week(seeded, user):
    d = ok(seeded.get("/v1/health/macro-weeks/2026-11-30", headers=h(user)))
    assert d["monday"] == "2026-11-30" and len(d["rows"]) == 7
    d["rows"][0]["values"] = ["1900", "150", "180", "60"]
    ok(seeded.put("/v1/health/macro-weeks/2026-11-30", json=d, headers=h(user)))
    assert next(t for t in state(seeded, user)["state"]["dayTargets"] if t["date"] == "2026-11-30")["macro"]["kcal"] == 1900
    r = ok(seeded.post("/v1/health/macro-week-templates", json={**d, "name": "减脂周"}, headers=h(user)))
    tid = r["result"]["id"]
    ok(seeded.put(f"/v1/health/macro-week-templates/{tid}", json={"name": "减脂"}, headers=h(user)))
    ok(seeded.post(f"/v1/health/macro-week-templates/{tid}/apply", json={"monday": "2026-12-07"}, headers=h(user)))
    assert next(t for t in state(seeded, user)["state"]["dayTargets"] if t["date"] == "2026-12-07")["macro"]["kcal"] == 1900
    ok(seeded.delete(f"/v1/health/macro-week-templates/{tid}", headers=h(user)))
    assert all(t["id"] != tid for t in state(seeded, user)["state"]["macroWeekTemplates"])


def test_diet_templates(seeded, user):
    d = ok(seeded.get("/v1/health/diet-templates/draft?kind=day&date=2026-11-26&picked=breakfast&picked=dinner", headers=h(user)))
    assert d["kind"] == "day" and d["days"][0]
    r = ok(seeded.post("/v1/health/diet-templates", json={**d, "name": "练腿日"}, headers=h(user)))
    tid = r["result"]["id"]
    ok(seeded.post(f"/v1/health/diet-templates/{tid}/apply", json={"date": "2026-12-03"}, headers=h(user)))
    assert [m for m in state(seeded, user)["state"]["meals"] if m["date"] == "2026-12-03"]
    m = ok(seeded.get("/v1/health/diet-templates/draft?kind=meal&date=2026-11-26&session=dinner", headers=h(user)))
    mid = ok(seeded.post("/v1/health/diet-templates", json={**m, "name": "晚餐"}, headers=h(user)))["result"]["id"]
    ok(seeded.post(f"/v1/health/diet-templates/{mid}/apply", json={"date": "2026-12-04", "session": "dinner"}, headers=h(user)))
    w = ok(seeded.get("/v1/health/diet-templates/draft?kind=week&monday=2026-11-23", headers=h(user)))
    wid = ok(seeded.post("/v1/health/diet-templates", json={**w, "name": "一周"}, headers=h(user)))["result"]["id"]
    ok(seeded.post(f"/v1/health/diet-templates/{wid}/apply", json={"monday": "2026-12-07"}, headers=h(user)))
    assert len({m["date"] for m in state(seeded, user)["state"]["meals"] if "2026-12-07" <= m["date"] <= "2026-12-13"}) == 7
    for t in (tid, mid, wid):
        ok(seeded.delete(f"/v1/health/diet-templates/{t}", headers=h(user)))
    refused(seeded.post(f"/v1/health/diet-templates/{tid}/apply", json={"date": "2026-12-03"}, headers=h(user)), "找不到保存的一天")
    r = seeded.post("/v1/health/diet-templates/x/apply", json={"date": "2026-12-03", "monday": "2026-12-07"}, headers=h(user))
    assert r.status_code == 422 and r.json()["error"] == "invalid_input"
