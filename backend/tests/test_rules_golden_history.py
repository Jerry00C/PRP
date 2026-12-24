"""History view parity with the Swift App (tests/golden/rules_history.json, from GoldenHistoryTests.swift)."""
from dataclasses import asdict
from typing import Any

import pytest

from golden_support import fmt, load
from prp_backend.health.rules import history as H
from prp_backend.health.state import HealthState

STATE, CASES = load("rules_history.json")


def history_range(a: dict[str, Any]) -> H.HistoryRange:
    r = H.HistoryRange(a["today"])
    for op in a.get("ops", []):
        if "preset" in op:
            r.set(op["preset"])
        if "from" in op:
            r.set_from(op["from"])
        if "to" in op:
            r.set_to(op["to"])
        if "custom" in op:
            r.set_custom()
    return r


def feel(x: Any) -> Any:
    return x.value if x is not None else None


def run_view(v: H.LastRunView) -> dict[str, Any]:
    j = asdict(v)
    j["feel"] = feel(v.feel)
    return j


def dispatch(call: str, a: dict[str, Any], st: HealthState) -> Any:
    f = fmt(a)
    match call:
        case "exercisePage":
            p = H.exercise_page(a["exerciseId"], a.get("excludingSession"), a["limit"], st, f)
            return {"hasMore": p.hasMore, "cards": [{**asdict(c), "feel": feel(c.feel)} for c in p.cards]}
        case "exerciseFold":
            x = H.exercise_fold(a["exerciseId"], a.get("excludingSession"), st, f)
            return asdict(x) if x else None
        case "trainingDetail":
            d = H.training_detail(a["sessionId"], st, f)
            if d is None:
                return None
            j = asdict(d)
            j["feel"] = feel(d.feel)
            j["cards"] = [{**asdict(c), "run": run_view(c.run) if c.run else None} for c in d.cards]
            return j
        case "sessionDetail": return asdict(H.session_detail(a["sessionId"], st, f))
        case "lastRun":
            v = H.last_run(a["exerciseId"], a.get("excludingSession"), st, f)
            return None if v is None else {"view": run_view(v), "at": [H.last_run_at(v, s) for s in a["secs"]]}
        case "range":
            r = history_range(a["range"])
            return {"preset": r.preset, "from": r.start, "to": r.end, "earliest": r.earliest, "days": r.days, "note": r.note,
                    "contains": [r.contains(d) for d in ["2026-11-20", "2026-11-25", "2026-11-29"]]}
        case "trainingHistory":
            h = H.training_history(history_range(a["range"]), st, f)
            j = asdict(h)
            for g in j["groups"]:
                for r in g["rows"]:
                    r["type"] = r["type"].value
            return j
        case "mealHistory": return asdict(H.meal_history(history_range(a["range"]), st))
        case "mealDayDetail": return asdict(H.meal_day_detail(a["date"], st, a["timeZone"]))
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("i", range(len(CASES)), ids=lambda i: f"{i}-{CASES[i]['call']}")
def test_matches_swift(i: int) -> None:
    c = CASES[i]
    assert dispatch(c["call"], c["args"], STATE) == c["result"]
