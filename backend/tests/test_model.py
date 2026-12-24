"""Every kind of record the Swift App stores (tests/golden/rows.json, written by Packages/PRPCloud GoldenRowsTests)
must be read and written back to the same JSON."""
import json
from pathlib import Path

import pytest

from prp_backend import rows
from prp_backend.health import model as h

GOLDEN = json.loads((Path(__file__).parent / "golden" / "rows.json").read_text())


@pytest.mark.parametrize("row", GOLDEN, ids=[f"{r['module']}.{r['kind']}.{r['id']}" for r in GOLDEN])
def test_round_trip(row):
    value = rows.decode(row["module"], row["kind"], row["id"], row["payload"])
    assert rows.encode(value) == row["payload"]


def test_golden_covers_every_kind():
    kinds = {(r["module"], r["kind"]) for r in GOLDEN}
    assert {("health", k) for k in rows.HEALTH_KINDS} - {("health", "weights")} <= kinds
    assert {("mind", k) for k in rows.MIND_KINDS} <= kinds
    assert ("health", "meta") in kinds


def test_portion_qty_null_is_written():
    assert h.PortionItem(ingredientId="a", qty=None).dump() == {"ingredientId": "a", "qty": None}
    meal = h.Meal(date="2026-12-01", mealSession="lunch", items=[h.PortionItem(ingredientId="a", qty=None)])
    assert meal.id == "2026-12-01:lunch"
    assert meal.dump()["items"] == [{"ingredientId": "a", "qty": None}]
    assert "note" not in meal.dump()


def test_youtube_id_is_filled_and_bad_urls_fail():
    c = h.ExerciseCategory.model_validate({"id": "c", "name": "n", "type": "yoga", "targetMuscle": [],
                                            "video": {"type": "youtube", "url": "https://www.youtube.com/watch?v=abcdefghijk&t=1"}})
    assert c.video.videoId == "abcdefghijk"
    with pytest.raises(ValueError):
        h.ExerciseCategory.model_validate({"id": "c", "name": "n", "type": "yoga", "targetMuscle": [],
                                           "video": {"type": "url", "url": "ftp://x"}})


def test_empty_macro_tags_are_dropped():
    i = h.Ingredient.model_validate({"id": "i", "name": "n", "category": "food", "unit": {"kind": "piece", "label": "1 个"},
                                     "macro": {"kcal": 1, "protein": 0, "carb": 0, "fat": 0}, "macroTags": []})
    assert "macroTags" not in i.dump()


def test_run_record_always_writes_logs():
    r = h.Workout.model_validate({"id": "w", "sessionId": "s", "order": 0, "status": "done",
                                  "actual": [{"type": "run", "exerciseId": "x", "durationSec": 60}]})
    assert r.dump()["actual"][0] == {"type": "run", "exerciseId": "x", "durationSec": 60, "speedLog": [], "heartLog": []}
