"""Rule parity with the Swift App: every case in tests/golden/rules_*.json was run by the Swift rules
(Packages/PRPCloud/Tests/HealthCloudTests/Golden*Tests.swift) on the golden state; Python must give the same result."""
from typing import Any

import pytest

from golden_support import fmt, golden_rows, load, ops, result, state_from
from prp_backend.health.model import CategoryType
from prp_backend.health.rules import library, plan_edit
from prp_backend.health.state import HealthState

STATE, CASES = load("rules_plan_edit.json")


def sets_reps(a: dict[str, Any]) -> library.SetsRepsForm:
    return library.SetsRepsForm(sets=a.get("sets"), reps=a.get("reps"), repsMax=a.get("repsMax"), weightKg=a.get("weightKg"),
                                rir=a.get("rir"), rirMin=a.get("rirMin"), restSec=a.get("restSec"),
                                perSide=a.get("perSide", False), bodyweight=a.get("bodyweight", False), prTest=a.get("prTest", False))


def adjust_form(a: dict[str, Any]) -> plan_edit.AdjustForm:
    if a["type"] == "setsReps":
        return sets_reps(a)
    if a["type"] == "timed":
        return library.TimedForm(durations=a["durations"], restSec=a.get("restSec"))
    return plan_edit.RunRowsForm([plan_edit.RunRow(**r) for r in a["rows"]])


def variant_form(a: dict[str, Any]) -> library.VariantForm:
    if a["type"] == "runLines":
        return library.RunLinesForm(a["lines"])
    return adjust_form(a)


def draft_json(d: plan_edit.SessionDraft) -> dict[str, Any]:
    return {"id": d.id, "date": d.date, "type": d.type.value, "title": d.title, "plannedStart": d.plannedStart,
            "plannedMin": d.plannedMin, "videoURL": d.videoURL, "videoTitle": d.videoTitle, "videoMinutes": d.videoMinutes,
            "items": [{"id": i.id, "exerciseId": i.exerciseId, "supersetId": i.supersetId} for i in d.items]}


def form_json(f: plan_edit.AdjustForm) -> dict[str, Any]:
    if isinstance(f, library.SetsRepsForm):
        return {"type": "setsReps", "sets": f.sets, "reps": f.reps, "repsMax": f.repsMax, "weightKg": f.weightKg, "rir": f.rir,
                "rirMin": f.rirMin, "restSec": f.restSec, "perSide": f.perSide, "bodyweight": f.bodyweight, "prTest": f.prTest}
    if isinstance(f, library.TimedForm):
        return {"type": "timed", "durations": f.durations, "restSec": f.restSec}
    return {"type": "run", "rows": [{"name": r.name, "minutes": r.minutes, "speed": r.speed, "incline": r.incline} for r in f.rows]}


def dispatch(call: str, a: dict[str, Any], st: HealthState) -> Any:
    P, M = plan_edit, library
    f = fmt(a)
    match call:
        case "save":
            d = a["draft"]
            draft = P.SessionDraft(id=d.get("id"), date=d["date"], type=CategoryType(d["type"]), title=d["title"],
                                   plannedStart=d["plannedStart"], plannedMin=d["plannedMin"],
                                   items=[P.DraftItem(i["id"], i.get("exerciseId"), i.get("supersetId")) for i in d["items"]],
                                   videoURL=d["videoURL"], videoTitle=d["videoTitle"], videoMinutes=d["videoMinutes"])
            n = 0

            def new_id(p: str) -> str:
                nonlocal n
                n += 1
                return f"new_{p}_{n}"
            return result(lambda: P.save(draft, st, a["today"], new_id),
                          lambda r: {"ops": ops(r.changes, st), "sessionId": r.sessionId})
        case "delete":
            return result(lambda: P.delete(a["sessionId"], st), lambda c: ops(c, st))
        case "draft":
            d = P.draft(a["sessionId"], st)
            return draft_json(d) if d else None
        case "canEdit":
            return P.can_edit(st.session(a["sessionId"]), a.get("active"))
        case "time":
            return P.time(a["text"])
        case "picker":
            p = P.picker(CategoryType(a["type"]), a["query"], st, f)
            return {"categories": [{"id": c.id, "name": c.name, "variants": [v.__dict__ for v in c.variants]} for c in p.categories],
                    "supersets": [s.__dict__ for s in p.supersets]}
        case "usage":
            return P.usage(a["variantId"], st)
        case "form":
            return form_json(P.form(st.exercise(a["exerciseId"]).setting, f))
        case "adjustOnlyThis":
            return result(lambda: P.adjust_only_this(a["workoutId"], adjust_form(a["form"]), st, f, a["newId"]), lambda c: ops(c, st))
        case "adjustLibrary":
            return result(lambda: P.adjust_library(a["variantId"], adjust_form(a["form"]), st, f), lambda c: ops(c, st))
        case "adjustSuperset":
            return result(lambda: P.adjust_superset(a["workoutId"], a["onlyThis"], a["rounds"], a["rest"], st, a["newId"]),
                          lambda c: ops(c, st))
        case "updateVariant":
            return result(lambda: P.update_variant(a["variantId"], a["name"], adjust_form(a["form"]), st, f), lambda c: ops(c, st))
        case "restRange":
            r = M.rest_range(a["text"])
            return {"min": r[0], "max": r[1]} if r else None
        case "addSuperset":
            return result(lambda: M.add_superset(a["name"], a["exerciseIds"], a["rounds"], a["rest"], st, a["newId"]),
                          lambda c: ops(c, st))
        case "saveCategory":
            d = a["draft"]
            cd = M.CategoryDraft(id=d.get("id"), name=d["name"], type=CategoryType(d["type"]), muscles=d["muscles"], cue=d["cue"],
                                 prKg=d.get("prKg"), videoURL=d["videoURL"], removeVideo=d["removeVideo"])
            return result(lambda: M.save_category(cd, st, a["newId"]), lambda c: ops(c, st))
        case "addVariant":
            return result(lambda: M.add_variant(a["categoryId"], a["name"], variant_form(a["form"]), st, a["newId"]),
                          lambda c: ops(c, st))
        case "deleteVariant":
            return result(lambda: M.delete_variant(a["id"], st), lambda c: ops(c, st))
        case "deleteCategory":
            return result(lambda: M.delete_category(a["id"], st), lambda c: ops(c, st))
        case "libraryRows":
            t = a.get("type")
            return [{**r.__dict__, "type": r.type.value} for r in M.library_rows(st, CategoryType(t) if t else None, a["query"], f)]
        case "variantHistory":
            return M.variant_history(a["exerciseId"], st, f)
        case "variantInUse":
            return M.variant_in_use(a["id"], st)
        case "categoryInUse":
            return M.category_in_use(a["id"], st)
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("case", CASES, ids=[f"{i}-{c['call']}" for i, c in enumerate(CASES)])
def test_plan_edit_matches_swift(case):
    assert dispatch(case["call"], case["args"], STATE) == case["result"]


def test_the_state_is_not_changed_by_the_rules():
    before = state_from(golden_rows())
    for c in CASES:
        dispatch(c["call"], c["args"], STATE)
    assert [s.dump() for s in STATE.sessions] == [s.dump() for s in before.sessions]
    assert [w.dump() for w in STATE.workouts] == [w.dump() for w in before.workouts]
    assert [x.dump() for x in STATE.exercises] == [x.dump() for x in before.exercises]
    assert [x.dump() for x in STATE.supersets] == [x.dump() for x in before.supersets]
    assert [x.dump() for x in STATE.categories] == [x.dump() for x in before.categories]
