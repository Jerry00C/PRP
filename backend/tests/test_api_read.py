"""Read routes for computed values: each answers what the ported rule gives for the user's state, display units and
「今天」 (the golden tests check the rules; these check the wiring, the parameters and the JSON)."""
import pytest
from fastapi.encoders import jsonable_encoder as enc

from prp_backend import rows
from prp_backend.api_write import train_format
from prp_backend.health.model import CategoryType, IngredientCategory, MacroTag
from prp_backend.health.rules import (day_plan, diet, diet_save, foods, history, library, macro_week, meal_types,
                                      plan_edit, train_save, training, yoga)
from test_api_training import start_and_finish
from test_api_write import client, h, seed, store  # noqa: F401  (fixtures)

TODAY = "2026-11-25"


@pytest.fixture()
def done(client, store, user):  # noqa: F811
    seed(store, user, "health")
    start_and_finish(client, user)          # s_1125_1 done today
    return client


def loaded(store, user):  # noqa: F811
    x = rows.health_load([{"kind": r.kind, "id": r.id, "payload": r.payload} for r in store.load(user, "health")])
    return x.state, train_format(x.prefs, "Asia/Tokyo")


def get(c, user, path, status=200):
    r = c.get(path, headers=h(user))
    assert r.status_code == status, r.json()
    return r.json()


def post(c, user, path, body):
    r = c.post(path, json=body, headers=h(user))
    assert r.status_code == 200, r.json()
    return r.json()


# MARK: diet

def test_diet_day_foods_meal_types_and_targets(done, store, user):  # noqa: F811
    s, f = loaded(store, user)
    assert f.weightUnit.value == "lb"
    assert get(done, user, f"/v1/health/days/{TODAY}/diet") == enc({
        "date": TODAY, "meals": diet.meals_on(TODAY, s), "planned": diet.planned_total(TODAY, s),
        "logged": diet.logged_total(TODAY, s), "target": diet.target(TODAY, s)})
    assert get(done, user, "/v1/health/foods?category=food&tag=protein&q=鸡") == enc({
        "counts": foods.food_counts(s), "rows": foods.food_rows(s, IngredientCategory.food, MacroTag.protein, "鸡")})
    assert get(done, user, "/v1/health/foods?category=supplement")["rows"] == enc(foods.food_rows(s, IngredientCategory.supplement, None, ""))
    assert get(done, user, "/v1/health/food-picker") == enc(diet.picker_groups(s))
    assert get(done, user, "/v1/health/meal-types") == enc(meal_types.rows(s))
    assert get(done, user, "/v1/health/targets/week?start=2026-11-23") == enc({
        "rows": foods.goal_rows("2026-11-23", s, TODAY), "ownDays": foods.own_day_count(s, TODAY)})
    i = foods.MacroInput(kcal=2000, protein=150, carb=200, fat=60)
    assert post(done, user, "/v1/health/targets/preview", {"kcal": 2000, "protein": 150, "carb": 200, "fat": 60}) == enc({
        "valid": True, "hint": foods.target_hint(i), "split": foods.split(foods.macro(i))})
    assert post(done, user, "/v1/health/targets/preview", {"kcal": 2000}) == {
        "valid": False, "hint": foods.target_hint(foods.MacroInput(kcal=2000)), "split": None}
    assert get(done, user, "/v1/health/foods?category=meat", 422)["error"] == "invalid_input"


def test_day_plan_week_and_saved_diet_helpers(done, store, user):  # noqa: F811
    s, _ = loaded(store, user)
    d = get(done, user, "/v1/health/days/2026-11-26/plan")
    assert post(done, user, "/v1/health/days/2026-11-26/plan/total", d) == enc(day_plan.total(day_plan.draft("2026-11-26", s), s))
    ct = day_plan.clear_text("2026-11-26", s, TODAY)
    assert get(done, user, "/v1/health/days/2026-11-26/plan/clear-text") == ({"title": ct[0], "message": ct[1]} if ct else None)
    assert get(done, user, f"/v1/health/days/{TODAY}/meal-picks") == enc({
        "picks": diet_save.picks(TODAY, s), "defaultPicked": sorted(diet_save.default_picked(TODAY, s))})
    assert get(done, user, "/v1/health/days/overwrite-note?date=2026-11-24&date=2026-11-25") == {
        "note": diet_save.overwrite_note(["2026-11-24", "2026-11-25"], s)}
    w = get(done, user, "/v1/health/macro-weeks/2026-11-23")
    mw = macro_week.draft("2026-11-23", s)
    r = post(done, user, "/v1/health/macro-weeks/2026-11-23/preview", {"draft": w, "action": "useTotal"})
    assert r == enc({"draft": macro_week.use_total(mw, s), "warnings": [macro_week.row_warning(x) for x in macro_week.use_total(mw, s).rows]})
    r = post(done, user, "/v1/health/macro-weeks/2026-11-23/preview", {"draft": w, "action": "copyMonday"})
    assert r["draft"] == enc(macro_week.copy_monday(mw))
    assert post(done, user, "/v1/health/macro-weeks/2026-11-23/preview", {"draft": w})["draft"] == w
    t = get(done, user, f"/v1/health/diet-templates/draft?kind=day&date={TODAY}")
    assert post(done, user, "/v1/health/diet-templates/total", t) == enc(
        diet_save.macro(diet_save.draft_day(TODAY, diet_save.default_picked(TODAY, s), s), s))


# MARK: training

def test_library_lists_and_pickers(done, store, user):  # noqa: F811
    s, f = loaded(store, user)
    assert get(done, user, "/v1/health/library?type=weight&q=press") == enc(library.library_rows(s, CategoryType.weight, "press", f))
    assert get(done, user, "/v1/health/library") == enc(library.library_rows(s, None, "", f))
    assert get(done, user, "/v1/health/supersets?q=face") == enc(library.superset_rows(s, "face", f))
    assert get(done, user, "/v1/health/superset-members?ids=ex_fly_2x12&ids=ex_scappush_2x12") == enc(
        library.superset_members(["ex_fly_2x12", "ex_scappush_2x12"], s, f))
    assert get(done, user, "/v1/health/variants/ex_bench_3x5/history") == enc({
        "history": library.variant_history("ex_bench_3x5", s, f), "plannedUses": plan_edit.usage("ex_bench_3x5", s)})
    assert get(done, user, "/v1/health/plan-picker?type=run&q=") == enc(plan_edit.picker(CategoryType.run, "", s, f))
    assert get(done, user, "/v1/health/yoga/videos?exclude=s_1126_0") == enc(yoga.recent_videos(s, "s_1126_0"))
    get(done, user, "/v1/health/variants/nope/history", 404)


def test_history_and_training_views(done, store, user):  # noqa: F811
    s, f = loaded(store, user)
    r = history.HistoryRange(TODAY)
    r.set("last14")
    assert get(done, user, "/v1/health/history/training?preset=last14") == enc({
        "range": {"preset": "last14", "from": r.start, "to": r.end, "days": r.days, "note": r.note},
        **enc(history.training_history(r, s, f))})
    r2 = history.HistoryRange(TODAY)
    r2.set_from("2026-11-20")
    r2.set_to("2026-11-25")
    got = get(done, user, "/v1/health/history/training?from=2026-11-20&to=2026-11-25")
    assert got["range"]["preset"] is None and {k: v for k, v in got.items() if k != "range"} == enc(history.training_history(r2, s, f))
    assert get(done, user, "/v1/health/history/meals?preset=last7")["range"]["from"] == "2026-11-19"
    r3 = history.HistoryRange(TODAY)
    r3.set("last7")
    got = get(done, user, "/v1/health/history/meals?preset=last7")
    assert {k: v for k, v in got.items() if k not in ("range", "weeks")} == enc(history.meal_history(r3, s))
    assert got["weeks"] == enc(history.meal_weeks(history.meal_history(r3, s), TODAY))
    assert get(done, user, "/v1/health/history/meals/2026-11-24") == enc(history.meal_day_detail("2026-11-24", s, "Asia/Tokyo"))
    assert get(done, user, "/v1/health/history/sessions/s_1125_1") == {**enc(history.session_detail("s_1125_1", s, f)), "canEdit": True}
    assert get(done, user, "/v1/health/sessions/s_1125_1/detail") == {**enc(history.training_detail("s_1125_1", s, f)), "canEdit": True}
    assert get(done, user, "/v1/health/history/sessions/s_1127_1")["canEdit"] is False          # not done yet: nothing to edit
    assert get(done, user, "/v1/health/sessions/s_1125_1/diffs") == enc(train_save.diffs("s_1125_1", s, f))
    assert get(done, user, "/v1/health/exercises/ex_bench_3x5/history?limit=5") == enc(history.exercise_page("ex_bench_3x5", None, 5, s, f))
    assert get(done, user, "/v1/health/exercises/ex_bench_3x5/history/fold?exclude=s_1126_1") == enc(
        history.exercise_fold("ex_bench_3x5", "s_1126_1", s, f))
    assert get(done, user, "/v1/health/exercises/rx_z2_30/last-run") == enc(history.last_run("rx_z2_30", None, s, f))
    assert get(done, user, "/v1/health/exercises/ex_bench_3x5/last-best") == enc(training.last_best("ex_bench_3x5", s))
    assert get(done, user, "/v1/health/history/training?preset=last99", 422)["error"] == "invalid_input"
    assert get(done, user, "/v1/health/history/training?preset=last7&from=2026-11-20", 422)["error"] == "invalid_input"
    get(done, user, "/v1/health/history/sessions/nope", 404)
    get(done, user, "/v1/health/sessions/s_1126_1/detail", 404)


def test_reads_need_login(done):
    assert done.get("/v1/health/library").status_code == 401
