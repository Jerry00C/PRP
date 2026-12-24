"""Diet rule parity with the Swift App (tests/golden/rules_diet.json, from GoldenDietTests.swift)."""
from dataclasses import asdict
from typing import Any

import pytest

from golden_support import load, ops, result
from prp_backend.health.model import DayMeals, IngredientCategory, Macro, MacroTag, PortionItem, UnitKind
from prp_backend.health.rules import day_plan, diet, diet_save, foods, macro_week, meal_types
from prp_backend.health.state import HealthState

STATE, CASES = load("rules_diet.json")


def items(a: list[dict[str, Any]]) -> list[PortionItem]:
    return [PortionItem(ingredientId=x["ingredientId"], qty=x["qty"]) for x in a]


def macro_json(m: Macro) -> dict[str, Any]:
    return m.dump()


def template_draft_json(d: diet_save.DietTemplateDraft) -> dict[str, Any]:
    return {"id": d.id, "kind": d.kind, "name": d.name, "days": [[m.dump() for m in day] for day in d.days]}


def week_row(r: dict[str, Any]) -> macro_week.MacroWeekRow:
    return macro_week.MacroWeekRow(r["date"], r["label"], list(r["values"]), r["own"])


def week_draft(a: dict[str, Any]) -> macro_week.MacroWeekDraft:
    return macro_week.MacroWeekDraft(a["monday"], [week_row(r) for r in a["rows"]])


def day_draft(a: dict[str, Any]) -> day_plan.DayPlanDraft:
    return day_plan.DayPlanDraft(a["date"], [day_plan.Section(s["id"], s["session"], s["name"], s["logged"], s["skipped"],
                                                              [day_plan.Row(r["ingredientId"], r["text"]) for r in s["rows"]])
                                             for s in a["sections"]])


def macro_input(a: dict[str, Any]) -> foods.MacroInput:
    return foods.MacroInput(kcal=a.get("kcal"), protein=a.get("protein"), carb=a.get("carb"), fat=a.get("fat"))


def dispatch(call: str, a: dict[str, Any], st: HealthState) -> Any:
    now = diet.timestamp(a["now"], "Asia/Tokyo") if isinstance(a.get("now"), (int, float)) else None
    o = lambda c: ops(c, st)  # noqa: E731
    match call:
        case "macroOf": return macro_json(diet.macro_of(items(a["items"]), st))
        case "plannedTotal": return macro_json(diet.planned_total(a["date"], st))
        case "loggedTotal": return macro_json(diet.logged_total(a["date"], st))
        case "target":
            t = diet.target(a["date"], st)
            return {"macro": macro_json(t.macro), "isDaily": t.isDaily} if t else None
        case "tags": return {g.id: [t.value for t in diet.tags(g)] for g in st.ingredients}
        case "pickerGroups": return [{"title": g.title, "items": [x.id for x in g.items]} for g in diet.picker_groups(st)]
        case "qtyError": return diet.qty_error(a["qty"], UnitKind(a["kind"]))
        case "log": return result(lambda: diet.log(a["id"], st, a["today"], now), o)
        case "undo": return o(diet.undo(a["id"], st))
        case "toggleSkip": return result(lambda: diet.toggle_skip(a["id"], st), o)
        case "arrange": return o(diet.arrange(a["date"], a["session"], st))
        case "save": return result(lambda: diet.save(a["id"], items(a["items"]), a["log"], st, a["today"], now), o)
        case "picks": return [{k: v for k, v in asdict(p).items() if k != "session"} for p in diet_save.picks(a["date"], st)]
        case "defaultPicked": return sorted(diet_save.default_picked(a["date"], st))
        case "draftDay": return template_draft_json(diet_save.draft_day(a["date"], set(a["picked"]), st))
        case "draftMeal": return template_draft_json(diet_save.draft_meal(a["date"], a["session"], st))
        case "draftWeek": return template_draft_json(diet_save.draft_week(a["monday"], a["onlyLogged"], st))
        case "canSaveWeek": return diet_save.can_save_week(a["monday"], a["today"])
        case "saveTemplate":
            d = a["draft"]
            draft = diet_save.DietTemplateDraft(d["kind"], d["name"], [[DayMeals.model_validate(m) for m in day] for day in d["days"]],
                                                d.get("id"))
            return result(lambda: diet_save.save(draft, st, a["newId"], a["now"]), o)
        case "templateMacro":
            d = diet_save.DietTemplateDraft("week", "", [[DayMeals.model_validate(m) for m in day] for day in a["days"]])
            return macro_json(diet_save.macro(d, st))
        case "overwriteNote": return diet_save.overwrite_note(a["dates"], st)
        case "applyDay": return result(lambda: diet_save.apply_day(a["id"], a["date"], st), o)
        case "applyWeek": return result(lambda: diet_save.apply_week(a["id"], a["monday"], st), o)
        case "applyMeal": return result(lambda: diet_save.apply_meal(a["id"], a["date"], a["session"], st), o)
        case "deleteTemplate": return o(diet_save.delete_template(a["id"]))
        case "mealTypeRows": return [asdict(r) for r in meal_types.rows(st)]
        case "mealTypeAdd": return result(lambda: meal_types.add(a["name"], st, "mt_new"), o)
        case "mealTypeRename": return result(lambda: meal_types.rename(a["id"], a["name"], st), o)
        case "mealTypeHidden": return result(lambda: meal_types.set_hidden(a["id"], a["hidden"], st), o)
        case "mealTypeReorder": return o(meal_types.reorder(a["ids"], st))
        case "mealTypeDelete": return result(lambda: meal_types.delete(a["id"], st), o)
        case "mealTypeShort": return meal_types.short(a["session"], st)
        case "macroWeekDraft": return asdict(macro_week.draft(a["monday"], st))
        case "macroWeekSave": return result(lambda: macro_week.save(week_draft(a["draft"]), st), o)
        case "macroWeekUseTotal": return asdict(macro_week.use_total(week_draft(a["draft"]), st))
        case "macroWeekCopyMonday": return asdict(macro_week.copy_monday(week_draft(a["draft"])))
        case "macroWeekRowWarning": return macro_week.row_warning(week_row(a["row"]))
        case "macroWeekSaveTemplate":
            return result(lambda: macro_week.save_template(week_draft(a["draft"]), a["name"], st, a["newId"], a["now"]), o)
        case "macroWeekApply": return result(lambda: macro_week.apply(a["id"], a["monday"], st), o)
        case "dayPlanDraft": return asdict(day_plan.draft(a["date"], st))
        case "dayPlanTotal":
            t = day_plan.total(day_draft(a["draft"]), st)
            return macro_json(t) if t else None
        case "dayPlanSave": return result(lambda: day_plan.save(day_draft(a["draft"]), st), o)
        case "dayPlanClear": return o(day_plan.clear(a["date"], st))
        case "dayPlanClearText":
            t = day_plan.clear_text(a["date"], st, a["today"])
            return {"title": t[0], "message": t[1]} if t else None
        case "deleteMeal": return result(lambda: day_plan.delete_meal(a["id"], st), o)
        case "foodCounts": return asdict(foods.food_counts(st))
        case "foodRows":
            tag = MacroTag(a["tag"]) if a.get("tag") else None
            return [{**asdict(r), "tags": [t.value for t in r.tags]}
                    for r in foods.food_rows(st, IngredientCategory(a["category"]), tag, a["query"])]
        case "saveFood":
            d = a["draft"]
            f = foods.FoodDraft(name=d["name"], category=IngredientCategory(d["category"]), unit=UnitKind(d["unit"]),
                                protein=d.get("protein"), carb=d.get("carb"), fat=d.get("fat"),
                                tags=[MacroTag(t) for t in d["tags"]], id=d.get("id"))
            return result(lambda: foods.save_food(f, st, a["newId"]), o)
        case "deleteFood": return result(lambda: foods.delete_food(a["id"], st), o)
        case "saveTotalTarget": return result(lambda: foods.save_total_target(macro_input(a["input"])), o)
        case "targetHint": return foods.target_hint(macro_input(a["input"]))
        case "split": return [{"tag": p.tag.value, "share": p.share, "text": p.text} for p in foods.split(Macro(**a["macro"]))]
        case "saveDayTarget": return result(lambda: foods.save_day_target(a["date"], macro_input(a["input"]), a["note"], st), o)
        case "clearDayTarget": return o(foods.clear_day_target(a["date"]))
        case "ownDayCount": return foods.own_day_count(st, a["today"])
        case "goalRows": return [asdict(r) for r in foods.goal_rows(a["weekStart"], st, a["today"])]
        case "kcalText": return diet.kcal_text(a["value"])
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("case", CASES, ids=[f"{i}-{c['call']}" for i, c in enumerate(CASES)])
def test_diet_matches_swift(case):
    assert dispatch(case["call"], case["args"], STATE) == case["result"]
