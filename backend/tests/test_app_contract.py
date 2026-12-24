"""The bodies exactly as the App builds them (HealthController): a draft from a GET, the path fields left out, nil
fields left out (Swift's JSON) or written as null where the App does so. Swift tests are gone; this keeps the two in step."""
import pytest

from test_api_write import client, h, seed, state, store  # noqa: F401  (fixtures)
from test_api_training import by_id, ok, start_and_finish


@pytest.fixture()
def seeded(client, store, user):  # noqa: F811
    seed(store, user, "health")
    return client


def test_record_and_day_plan_without_path_fields(seeded, user):
    start_and_finish(seeded, user)
    d = ok(seeded.get("/v1/health/sessions/s_1125_1/record", headers=h(user)))
    d.pop("sessionId")
    ok(seeded.put("/v1/health/sessions/s_1125_1/record", json=d, headers=h(user)))
    p = ok(seeded.get("/v1/health/days/2026-11-26/plan", headers=h(user)))
    p.pop("date")
    ok(seeded.put("/v1/health/days/2026-11-26/plan", json=p, headers=h(user)))


def test_macro_week_without_monday(seeded, user):
    d = ok(seeded.get("/v1/health/macro-weeks/2026-11-23", headers=h(user)))
    ok(seeded.put("/v1/health/macro-weeks/2026-11-23", json={k: v for k, v in d.items() if k != "monday"}, headers=h(user)))
    ok(seeded.post("/v1/health/macro-week-templates", json={**d, "name": "常规周"}, headers=h(user)))


def test_finish_with_nulls(seeded, user):
    r = ok(seeded.post("/v1/health/sessions/s_1125_1/start", headers=h(user)))["result"]
    body = {"drafts": r["drafts"], "skipReasons": {}, "feel": None, "distanceKm": {}, "runRanges": {}, "seconds": 600.4}
    ok(seeded.post("/v1/health/sessions/s_1125_1/finish", json=body, headers=h(user)))


def test_sets_reps_null_stays_null(seeded, user):
    """The App writes a cleared field as null: it must not turn into the default (3 sets)."""
    form = {"kind": "setsReps", "sets": None, "reps": 10, "repsMax": None, "weightKg": None, "rir": 3, "rirMin": None,
            "restSec": 90, "perSide": False, "bodyweight": False, "prTest": False}
    r = seeded.post("/v1/health/categories/cat_bench/variants", json={"name": "x", "form": form}, headers=h(user))
    assert r.status_code == 422, r.json()


def test_day_diet_draft_with_picked(seeded, user):
    d = ok(seeded.get("/v1/health/diet-templates/draft?kind=day&date=2026-11-25&picked=breakfast&picked=lunch", headers=h(user)))
    assert [m["mealSession"] for m in d["days"][0]] == ["breakfast", "lunch"]
    ok(seeded.post("/v1/health/diet-templates", json={**d, "name": "工作日"}, headers=h(user)))
    assert any(t["name"] == "工作日" for t in state(seeded, user)["state"]["dayTemplates"])


def test_category_and_food_without_nil_fields(seeded, user):
    r = ok(seeded.post("/v1/health/categories", json={"name": "Row", "type": "weight", "muscles": "", "cue": "", "videoURL": "",
                                                       "removeVideo": False}, headers=h(user)))
    assert by_id(state(seeded, user), "categories", r["result"]["categoryId"])["name"] == "Row"
    ok(seeded.post("/v1/health/foods", json={"name": "豆腐", "category": "food", "unit": "per100g", "protein": 8, "carb": 2, "fat": 4, "tags": []},
                   headers=h(user)))
    ok(seeded.put("/v1/health/targets/total", json={"kcal": 2200, "protein": 150, "carb": 220, "fat": 70}, headers=h(user)))
