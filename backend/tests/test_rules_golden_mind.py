"""一念 rule parity with the Swift App (tests/golden/rules_mind.json, from GoldenMindTests.swift)."""
import json
from dataclasses import asdict
from typing import Any

import pytest

from golden_support import GOLDEN
from prp_backend import rows
from prp_backend.mind import rules as R
from prp_backend.mind.model import MindEntry, MindMood
from prp_backend.mind.state import MindChanges, MindState

_G = json.loads((GOLDEN / "rules_mind.json").read_text())
STATE = MindState([MindMood.model_validate(m) for m in _G["state"]["moods"]],
                  [MindEntry.model_validate(e) for e in _G["state"]["entries"]]).normalized()
CASES = _G["cases"]


def variant(a: dict[str, Any], st: MindState) -> MindState:
    lists = [v for v in (a.get("hidden"), a.get("hidden_")) if isinstance(v, list)]  # setHidden's own `hidden` is the switch
    hide = {i for v in lists for i in v}
    moods = [m.model_copy(update={"hidden": True}) if m.id in hide else m for m in st.moods]
    moods += [MindMood(id=f"f_{i}", symbol="x", name=f"f{i}", order=100 + i, hidden=False, builtIn=False) for i in range(a.get("fill", 0))]
    return MindState(moods, list(st.entries)).normalized()


def ops(c: MindChanges) -> dict[str, Any]:
    return rows.mind_ops(c).json()


def result(f: Any, ok: Any) -> dict[str, Any]:
    try:
        v = f()
    except R.MindError as e:
        return {"error": e.message}
    return {"ok": ok(v)}


def ids() -> Any:
    n = 0

    def new() -> str:
        nonlocal n
        n += 1
        return f"new_{n}"
    return new


def dispatch(call: str, a: dict[str, Any], st0: MindState) -> Any:
    st = variant(a, st0)
    new = ids()
    match call:
        case "record": return result(lambda: R.record(a["moodId"], a["at"], a["timeZone"], st, new), ops)
        case "draft":
            d = R.draft(a["entryId"], st)
            return asdict(d) if d else None
        case "save":
            d = a["draft"]
            draft = R.EntryDraft(d.get("id"), d.get("moodId"), d.get("text", ""), d["at"], d["timeZone"])
            return result(lambda: R.save(draft, st, a["now"], new), lambda r: {"ops": ops(r[0]), "id": r[1]})
        case "delete": return ops(R.delete(a["id"]))
        case "todayMood": return R.today_mood(st, a["today"])
        case "recent": return [asdict(x) for x in R.recent(st, a["today"], a.get("count", 3))]
        case "days": return [asdict(x) for x in R.days(st, a["today"], a.get("limit"))]
        case "visibleMoods": return [m.id for m in R.visible_moods(st)]
        case "themeId": return R.theme_id(a.get("moodId"), st)
        case "seed": return ops(R.seed())
        case "saveMood":
            d = a["draft"]
            return result(lambda: R.save_mood(R.MoodDraft(d["symbol"], d["name"], d["color"], d.get("id")), st, new), ops)
        case "setHidden": return result(lambda: R.set_hidden(a["id"], a["hidden"], st), ops)
        case "deleteMood": return result(lambda: R.delete_mood(a["id"], st), ops)
        case "reorder": return result(lambda: R.reorder(a["ids"], st), ops)
        case "legacy": return ops(R.legacy([R.LegacyMood(**r) for r in a["rows"]]))
        case "day": return R.day(a["at"], a["timeZone"])
        case "adding": return R.adding(a["days"], a["day"])
        case "short": return R.short(a["day"])
        case "weekday": return R.weekday(a["day"])
    raise AssertionError(f"unknown call {call}")


@pytest.mark.parametrize("i", range(len(CASES)), ids=lambda i: f"{i}-{CASES[i]['call']}")
def test_matches_swift(i: int) -> None:
    c = CASES[i]
    assert dispatch(c["call"], c["args"], STATE) == c["result"]


def test_palettes() -> None:
    assert len(R.PALETTES) == 20
    assert [p.id for p in R.PALETTES[:5]] == [m.id for m in R.BUILT_INS]
