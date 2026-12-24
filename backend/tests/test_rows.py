"""Health state ⇄ rows, checked against the rows the Swift App wrote (tests/golden/rows.json)."""
import json
from pathlib import Path

import pytest

from prp_backend import rows
from prp_backend.health.state import HealthChanges, HealthState

GOLDEN = json.loads((Path(__file__).parent / "golden" / "rows.json").read_text())
HEALTH = [r for r in GOLDEN if r["module"] == "health"]


def loaded():
    return rows.health_load(HEALTH)


def test_load_reads_everything():
    l = loaded()
    s = l.state
    assert l.prefs == {"unit": "lb"}
    assert len(s.sessions) == 13 and len(s.meals) == 43 and len(s.workouts) == 19
    assert s.manualDietDays == {"2026-11-24"}
    assert [t.id for t in s.mealTypes] == ["breakfast", "mt_1"]
    assert s.macroTarget.macro.protein == 150.5
    assert [t.id for t in s.sessionTemplates] == ["st_g2", "st_g"]                 # newest first
    assert s.sessions == sorted(s.sessions, key=lambda x: (x.date, x.order, x.id))


def test_writing_the_whole_state_gives_the_swift_rows():
    s = loaded().state
    c = HealthChanges(categories=s.categories, exercises=s.exercises, supersets=s.supersets, ingredients=s.ingredients,
                      sessions=s.sessions, workouts=s.workouts, meals=s.meals, dayTargets=s.dayTargets,
                      macroTarget=s.macroTarget, mealTypes=s.mealTypes, manualDietDays=s.manualDietDays,
                      sessionTemplates=s.sessionTemplates, mealTemplates=s.mealTemplates, dayTemplates=s.dayTemplates,
                      weekTemplates=s.weekTemplates, macroWeekTemplates=s.macroWeekTemplates)
    ops = rows.health_ops(c, HealthState().applying(c))
    mine = {(r.kind, r.id): (r.date, r.payload) for r in ops.upsert}
    swift = {(r["kind"], r["id"]): (r["date"], r["payload"]) for r in HEALTH if not (r["kind"] == "meta" and r["id"] == "unit")}
    assert mine == swift


def test_apply_matches_reload():
    s = loaded().state
    sess = s.sessions[0]
    c = HealthChanges(deleteSessionIds={sess.id}, deleteWorkoutIds={w.id for w in s.workouts if w.sessionId == sess.id},
                      deleteTemplateIds={"mw_g"}, clearManualDietDays={"2026-11-24"}, manualDietDays={"2026-12-01"},
                      sessions=[s.sessions[1].model_copy(update={"title": "改了"})])
    after = s.applying(c).normalized()
    ops = rows.health_ops(c, after)
    assert ("macro_week_templates", "mw_g") in ops.delete and ("session_templates", "mw_g") in ops.delete
    # apply the ops to the row list the way the database does, then reload
    table = {(r["kind"], r["id"]): r for r in HEALTH}
    for k, i in ops.delete:
        table.pop((k, i), None)
    for r in ops.upsert:
        table[(r.kind, r.id)] = {"kind": r.kind, "id": r.id, "payload": r.payload}
    assert rows.health_load(list(table.values())).state == after
    assert after.manualDietDays == {"2026-12-01"}
    assert s.session(sess.id) is not None                                    # the original state is unchanged


def test_clear_all_keeps_units():
    o = rows.health_clear_all()
    assert "sessions" in o.clear and "meta" not in o.clear
    assert ("meta", "macroTarget") in o.delete and ("meta", "unit") not in o.delete


def test_bad_row_names_itself():
    with pytest.raises(ValueError, match="sessions/x"):
        rows.health_load([{"kind": "sessions", "id": "x", "payload": {"id": 1}}])
    assert rows.health_load([{"kind": "future", "id": "x", "payload": {}}]).state == HealthState()


def test_meal_types_fill_in_defaults():
    s = loaded().state
    ids = [t.id for t in s.meal_type_list]
    assert ids[:2] == ["breakfast", "mt_1"] and set(ids) >= {"wakeup", "lunch", "dinner"}
    assert s.meal_name("mt_1") == "下午茶" and s.meal_name("lunch") == "Lunch"
    assert "mt_1" not in [t.id for t in s.visible_meal_types]
