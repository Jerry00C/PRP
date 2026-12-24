"""Page content parity with the Swift App (tests/golden/rules_board.json, from GoldenBoardTests.swift): the calendar
window, the Train page, the Diet page and Mine → 模板. Swift's JSON leaves nil out; None is dropped here the same way."""
from typing import Any

import pytest
from fastapi.encoders import jsonable_encoder

from golden_support import fmt, load
from prp_backend.health.rules import board as B
from prp_backend.health.state import HealthState

STATE, CASES = load("rules_board.json")


def plain(v: Any) -> Any:
    if isinstance(v, dict):
        return {k: plain(x) for k, x in v.items() if x is not None}
    if isinstance(v, list):
        return [plain(x) for x in v]
    return v


def dispatch(call: str, a: dict[str, Any], st: HealthState) -> Any:
    f, today = fmt(a), a.get("today", "")
    window = B.CalendarWindow.make(today, st)
    train = B.TrainBoard(st, today, a.get("active"), f)
    diet = B.DietBoard(st, today, a.get("timeZone") or "Asia/Tokyo")
    match call:
        case "window": return window
        case "step":
            r = window.step(a["weekStart"], a["by"])
            return {"message": r.message} if r.message else {"weekStart": r.weekStart, "selected": r.selected}
        case "today": return train.today_card()
        case "week": return train.week_cells(a["weekStart"], a["selected"], window)
        case "dietWeek": return diet.week_cells(a["weekStart"], a["selected"], window)
        case "header": return train.day_header(a["date"])
        case "sessions": return train.sessions(a["date"])
        case "intake": return diet.intake(a["date"])
        case "dietCards": return diet.cards(a["date"])
        case "hasPlan": return diet.has_plan
        case "planSummary":
            from pydantic import TypeAdapter
            from prp_backend.health.rules import day_plan
            d = a["_draft"]
            return {"draft": d, "summary": day_plan.summary(TypeAdapter(day_plan.DayPlanDraft).validate_python(d), st)}
        case "templates": return B.template_rows(st)
        case "templateCards": return B.template_cards(st)
        case "macroWeekCards": return B.macro_week_cards(st)
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("i", range(len(CASES)), ids=lambda i: f"{i}-{CASES[i]['call']}")
def test_matches_swift(i: int) -> None:
    c = CASES[i]
    if c["call"] == "planSummary":
        c = {**c, "args": {**c["args"], "_draft": c["result"]["draft"]}}
    assert plain(jsonable_encoder(dispatch(c["call"], c["args"], STATE))) == c["result"]
