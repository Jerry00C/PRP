"""Import / export parity with the Swift App (tests/golden/rules_exchange.json, from GoldenExchangeTests.swift)."""
from typing import Any

import pytest

from golden_support import load, ops
from prp_backend.health import exchange as X
from prp_backend.health.rules.dates import DateRange
from prp_backend.health.state import HealthState

STATE, CASES = load("rules_exchange.json")


def preview_json(p: X.ImportPreview) -> dict[str, Any]:
    def ids(d: X.DiffList) -> dict[str, Any]:
        return {"added": [x.id for x in d.added], "conflicts": [x.id for x in d.conflicts]}
    m = p.macroTarget
    w = p.manualEdits
    return {"type": p.type.value,
            "diff": {"categories": ids(p.diff.categories), "exercises": ids(p.diff.exercises), "supersets": ids(p.diff.supersets),
                     "ingredients": ids(p.diff.ingredients), "conflictNames": p.diff.conflict_names},
            "sessions": [x.dump() for x in p.sessions], "workouts": [x.dump() for x in p.workouts], "meals": [x.dump() for x in p.meals],
            "dailyTargets": [x.dump() for x in p.dailyTargets], "days": p.days, "ignoredCount": p.ignoredCount,
            "replacedDays": p.replacedDays,
            "macroTarget": None if m is None else {"app": m.app.dump() if m.app else None, "file": m.file.dump(), "applies": m.applies},
            "newMealTypes": [x.dump() for x in p.newMealTypes],
            "manualEdits": None if w is None else {"days": w.days, "sessions": w.sessions, "dietDays": w.dietDays, "text": w.text},
            "total": p.total, "isEmpty": p.is_empty}


def failed(e: X.ImportError) -> dict[str, Any]:
    return {"error": e.message, "missing": e.missing, "ids": e.ids}


def dispatch(call: str, a: dict[str, Any], st: HealthState) -> Any:
    match call:
        case "import":
            r, o = a["range"], a["options"]
            data = (a["file"] + " " * a.get("pad", 0)).encode()
            try:
                parsed = X.parse(data, st)
            except X.ImportError as e:
                return failed(e)
            p = X.preview(parsed, st, a["today"], DateRange(r.get("from"), r.get("to")),
                          X.ImportOptions(o["overwriteLibrary"], o["replaceMacroTarget"]))
            return {"ok": {"preview": preview_json(p), "ops": ops(X.changes(p, st), st)}}
        case "seed":
            try:
                c = X.seed(a["library"].encode(), a["plan"].encode(), a["today"])
            except X.ImportError as e:
                return failed(e)
            return {"ok": ops(c, HealthState())}
        case "export":
            r = DateRange(a["range"].get("from"), a["range"].get("to"))
            f = X.records(st, r, a["exportedAt"])
            return {"file": f, "summary": [list(x) for x in X.summary(f)], "fileName": X.file_name(r)}
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("i", range(len(CASES)), ids=lambda i: f"{i}-{CASES[i]['call']}")
def test_matches_swift(i: int) -> None:
    c = CASES[i]
    assert dispatch(c["call"], c["args"], STATE) == c["result"]


def test_default_range_is_next_week() -> None:
    assert X.default_range("2026-11-25") == DateRange("2026-11-30", "2026-12-06")
    assert X.default_range("2026-11-30") == DateRange("2026-12-07", "2026-12-13")


def test_export_range_presets() -> None:
    assert X.export_range("last7", "2026-12-05") == DateRange("2026-11-29", "2026-12-05")
    assert X.export_range("last30", "2026-12-05") == DateRange("2026-11-06", "2026-12-05")
    assert X.export_range("week", "2026-12-05") == DateRange("2026-12-05", "2026-12-11")
    assert X.export_range("all", "2026-12-05") == DateRange()


def test_rejects_non_json_numbers_and_bad_bytes() -> None:
    for bad in [b'{"schemaVersion": NaN}', b"\xff\xfe\x00", b""]:
        with pytest.raises(X.ImportError, match="不是有效的 JSON"):
            X.parse(bad, STATE)


def test_true_is_not_a_number() -> None:
    f = b'{"schemaVersion": 5, "type": "prp_library", "categories": [{"id": "a", "name": "x", "type": "weight", "targetMuscle": [], "prKg": true}]}'
    with pytest.raises(X.ImportError, match="动作字段不完整或无效：a"):
        X.parse(f, STATE)
