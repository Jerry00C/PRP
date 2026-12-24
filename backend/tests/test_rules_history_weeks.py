"""Meal history grouped by week (Mine → 饮食历史): newest week first, average kcal over its rows, 「保存这一周」 from Sunday on."""
from prp_backend.health.rules import history
from prp_backend.health.rules.history import MealHistory, MealHistoryRow


def row(d: str, kcal: str) -> MealHistoryRow:
    return MealHistoryRow(d, d, "", kcal, "kcal")


def test_weeks_newest_first_with_average_and_save():
    h = MealHistory("0", "0", "3/14", [row("2026-11-25", "2000"), row("2026-11-24", "1801"), row("2026-11-18", "1500")])
    w = history.meal_weeks(h, "2026-11-26")
    assert [x.monday for x in w] == ["2026-11-23", "2026-11-16"]
    assert w[0].title == "11/23–11/29 · 平均 1900 kcal"           # (2000 + 1801) / 2 = 1900.5 → 1900
    assert [r.date for r in w[0].rows] == ["2026-11-25", "2026-11-24"]
    assert (w[0].canSave, w[1].canSave) == (False, True)           # this week's Sunday is 11/29
    assert history.meal_weeks(MealHistory("0", "0", "0/7", []), "2026-11-26") == []


def test_week_without_numbers_has_no_average():
    w = history.meal_weeks(MealHistory("0", "0", "1/7", [row("2026-11-24", "—")]), "2026-11-26")
    assert w[0].title == "11/23–11/29"
