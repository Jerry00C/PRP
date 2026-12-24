"""Training rule parity with the Swift App (tests/golden/rules_train.json, from GoldenTrainTests.swift)."""
from dataclasses import asdict
from typing import Any

import pytest

from golden_support import fmt, load, ops, result
from prp_backend.health.model import CategoryType, Feel, SessionVideo, TemplateItem
from prp_backend.health.rules import library, macro_week, record_edit, run, train_save, training, yoga
from prp_backend.health.rules.diet import timestamp
from prp_backend.health.state import HealthState
from test_rules_golden import form_json, variant_form
from test_rules_golden_diet import template_draft_json

STATE, CASES = load("rules_train.json")
TZ = "Asia/Tokyo"


def record_json(d: record_edit.RecordDraft) -> dict[str, Any]:
    j = asdict(d)
    j["type"] = d.type.value
    j["feel"] = d.feel.value if d.feel else None
    return j


def record_draft(a: dict[str, Any]) -> record_edit.RecordDraft:
    R = record_edit
    items = [R.Item(i["workoutId"], i["name"], [
        R.Part(p["exerciseId"], p["label"], p["kind"], [R.SetRow(**r) for r in p["rows"]], p["duration"], p["distance"],
               [R.LogRow(**r) for r in p["speedLog"]], [R.LogRow(**r) for r in p["heartLog"]]) for p in i["parts"]],
        i["isSuperset"], i["skipReason"]) for i in a["items"]]
    return R.RecordDraft(a["sessionId"], CategoryType(a["type"]), a["title"], a["minutes"], Feel(a["feel"]) if a.get("feel") else None,
                         items, a.get("nextRow", 0), a.get("originalMinutes", ""))


def template_json(d: train_save.SessionTemplateDraft) -> dict[str, Any]:
    return {"id": d.id, "name": d.name, "type": d.type.value, "title": d.title, "plannedStart": d.plannedStart,
            "plannedMin": d.plannedMin, "video": d.video.dump() if d.video else None, "items": [i.dump() for i in d.items]}


def started(a: dict[str, Any], st: HealthState) -> HealthState:
    c, _, _ = training.start(a["sessionId"], st, timestamp(a["startAt"], TZ))
    return st.applying(c)


def dispatch(call: str, a: dict[str, Any], st: HealthState) -> Any:
    o = lambda c: ops(c, st)  # noqa: E731
    f = fmt(a)
    match call:
        case "start":
            return result(lambda: training.start(a["sessionId"], st, timestamp(a["at"], TZ)),
                          lambda r: {"ops": o(r[0]), "workoutIds": r[1], "drafts": r[2]})
        case "finish":
            def go():
                s2 = started(a, st)
                c, toast, prs = training.finish(a["sessionId"], s2, a["drafts"], a["input"], a["seconds"], timestamp(a["now"], TZ))
                return {"ops": ops(c, s2), "toast": toast, "newPRs": prs}
            return result(go, lambda r: r)
        case "deleteRecord": return o(training.delete_record(a["sessionId"], st))
        case "lastBest":
            b = training.last_best(a["exerciseId"], st)
            return b.dump() if b else None
        case "recordCanEdit": return record_edit.can_edit(st.session(a["sessionId"]), a["today"])
        case "recordDraft":
            d = record_edit.draft(a["sessionId"], st, f)
            return record_json(d) if d else None
        case "recordAddSet":
            d = record_draft(a["draft"])
            record_edit.add_set(d, a["item"], a["part"], st, f)
            return record_json(d)
        case "recordSave": return result(lambda: record_edit.save(record_draft(a["draft"]), st, a["today"], f), o)
        case "yogaRecord":
            return result(lambda: yoga.record(a["sessionId"], a["completed"], Feel(a["feel"]) if a.get("feel") else None, a["note"],
                                              st, a["today"], a["at"]), o)
        case "yogaRecentVideos": return [v.dump() for v in yoga.recent_videos(st, a.get("excluding"), a.get("limit", 10))]
        case "yogaCanRecord": return yoga.can_record(st.session(a["sessionId"]), a["today"])
        case "parseCountdown": return run.parse_countdown(a["text"])
        case "defaultRanges": return [{"from": x, "to": y} for x, y in run.default_ranges(a["at"], a["durationSec"])]
        case "checkRanges": return run.check_ranges([(r["from"], r["to"]) for r in a["ranges"]], a["durationSec"])
        case "variantDiffs": return [asdict(d) for d in train_save.diffs(a["sessionId"], st, f)]
        case "variantSaveDraft":
            d = train_save.variant_draft(a["workoutId"], a["exerciseId"], st.exercise(a["exerciseId"]).name, a["date"], st, f)
            form = {"type": "runLines", "lines": d.form.lines} if isinstance(d.form, library.RunLinesForm) else form_json(d.form)
            return {"exerciseId": d.exerciseId, "asNew": d.asNew, "name": d.name, "form": form}
        case "plannedUses": return train_save.planned_uses(a["exerciseId"], st)
        case "variantSave":
            d = train_save.VariantSaveDraft(a["exerciseId"], a["asNew"], a["name"], variant_form(a["form"]))
            return result(lambda: train_save.save_variant(d, st, a["newId"]), lambda r: {"ops": o(r[0]), "variantId": r[1]})
        case "templateDraft": return template_json(train_save.template_draft(a["sessionId"], a["replacing"], st))
        case "trainTemplateSave":
            d = a["draft"]
            draft = train_save.SessionTemplateDraft(d["name"], CategoryType(d["type"]), d["title"], d["plannedStart"], d["plannedMin"],
                                                    [TemplateItem.model_validate(i) for i in d["items"]],
                                                    SessionVideo.model_validate(d["video"]) if d.get("video") else None, d.get("id"))
            return result(lambda: train_save.save_template(draft, st, a["newId"], a["now"]), o)
        case "trainTemplateApply":
            n = 0

            def new_id(p: str) -> str:
                nonlocal n
                n += 1
                return f"new_{p}_{n}"
            return result(lambda: train_save.apply(a["id"], a["date"], st, a["today"], new_id),
                          lambda r: {"ops": o(r.changes), "sessionId": r.sessionId})
        case "trainTemplateOpen":
            d = train_save.open_training(a["id"], st)
            return template_json(d) if d else None
        case "dietTemplateOpen":
            d = train_save.open_diet(a["id"], st)
            return template_draft_json(d) if d else None
        case "macroWeekRename": return result(lambda: macro_week.rename(a["id"], a["name"], st), o)
        case "supersetRows": return [asdict(r) for r in library.superset_rows(st, a["query"], f)]
        case "supersetDraft":
            d = library.superset_draft(a["id"], st)
            return asdict(d) if d else None
        case "supersetMembers": return [asdict(m) for m in library.superset_members(a["ids"], st, f)]
        case "supersetSave":
            d = a["draft"]
            return result(lambda: library.save_superset(library.SupersetDraft(d["id"], d["name"], d["exerciseIds"], d["rounds"], d["rest"]), st), o)
        case "supersetDelete": return result(lambda: library.delete_superset(a["id"], st), o)
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("case", CASES, ids=[f"{i}-{c['call']}" for i, c in enumerate(CASES)])
def test_train_matches_swift(case):
    assert dispatch(case["call"], case["args"], STATE) == case["result"]
