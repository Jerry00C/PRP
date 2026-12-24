"""饮食：保存一餐 / 一天 / 一周, and adding them back (DietSave.swift)."""
from __future__ import annotations

from dataclasses import dataclass

from prp_backend.health.model import (DayMeals, DayTemplate, Macro, Meal, MealTemplate, PortionItem, UnitKind, WeekTemplate,
                                      meal_id)
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import RuleError, count, swift_round, trim
from prp_backend.health.rules.diet import UNIT_TEXT, macro_of, qty_text
from prp_backend.health.state import HealthChanges, HealthState

WEEKDAYS = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]


@dataclass
class MealPick:
    id: str                    # the meal session
    session: str
    name: str
    status: str                # logged | skipped | planned
    items: str                 # 「Oats 30 g · Whole Egg 2 个」
    kcal: int


@dataclass
class DietTemplateDraft:
    """What will be saved. `days` has 1 day (a meal or a day) or 7 (a week, Monday first)."""
    kind: str                  # meal | day | week
    name: str
    days: list[list[DayMeals]]
    id: str | None = None


def _items(m: Meal) -> list[PortionItem]:
    return m.logged.items if m.logged else m.items


def day_meals(date: str, s: HealthState) -> list[Meal]:
    return sorted((m for m in s.meals if m.date == date), key=lambda m: s.meal_order(m.mealSession))


def item_text(items: list[PortionItem], s: HealthState) -> str:
    out = []
    for it in items:
        g = s.ingredient(it.ingredientId)
        t = f"{g.name if g else it.ingredientId} {qty_text(it.qty)}"
        if it.qty is not None:
            t += " " + UNIT_TEXT[g.unit.kind if g else UnitKind.per100g]
        out.append(t)
    return " · ".join(out)


def picks(date: str, s: HealthState) -> list[MealPick]:
    return [MealPick(id=m.mealSession, session=m.mealSession, name=s.meal_name(m.mealSession),
                     status="logged" if m.is_logged else "skipped" if m.skipped is True else "planned",
                     items=item_text(_items(m), s), kcal=int(swift_round(macro_of(_items(m), s).kcal)))
            for m in day_meals(date, s)]


def default_picked(date: str, s: HealthState) -> set[str]:
    return {m.mealSession for m in day_meals(date, s) if m.is_logged}


def _meals(date: str, picked, s: HealthState) -> list[DayMeals]:
    return [DayMeals(mealSession=m.mealSession, items=list(_items(m)), note=m.note) for m in day_meals(date, s) if picked(m)]


def day_name(date: str) -> str:
    return f"{dates.short(date)} {WEEKDAYS[dates.weekday(date) - 1]}"


def draft_day(date: str, picked: set[str], s: HealthState) -> DietTemplateDraft:
    return DietTemplateDraft("day", day_name(date), [_meals(date, lambda m: m.mealSession in picked, s)])


def draft_meal(date: str, session: str, s: HealthState) -> DietTemplateDraft:
    return DietTemplateDraft("meal", f"{s.meal_name(session)} · {dates.short(date)}",
                             [_meals(date, lambda m: m.mealSession == session, s)])


def draft_week(monday: str, only_logged: bool, s: HealthState) -> DietTemplateDraft:
    """Monday … Sunday; `only_logged` keeps just the logged meals."""
    return DietTemplateDraft("week", f"{dates.short(monday)} 那周",
                             [_meals(dates.adding(i, monday), lambda m: not only_logged or m.is_logged, s) for i in range(7)])


def can_save_week(monday: str, today: str) -> bool:
    """「保存这一周」 shows from the week's Sunday on."""
    return today >= dates.adding(6, monday)


def macro(d: DietTemplateDraft, s: HealthState) -> Macro:
    return macro_of([it for day in d.days for m in day for it in m.items], s)


def save(d: DietTemplateDraft, s: HealthState, new_id: str, now: str) -> HealthChanges:
    name = trim(d.name)
    if not name or count(name) > 40:
        raise RuleError("请输入名字")
    if not any(day for day in d.days):
        raise RuleError("至少放一餐")
    c = HealthChanges()
    if d.kind == "meal":
        old = next((t for t in s.mealTemplates if t.id == d.id), None) if d.id else None
        c.mealTemplates = [MealTemplate(id=old.id if old else new_id, name=name, items=list(d.days[0][0].items) if d.days[0] else [],
                                        createdAt=old.createdAt if old else now, uses=old.uses if old else 0)]
    elif d.kind == "day":
        old = next((t for t in s.dayTemplates if t.id == d.id), None) if d.id else None
        c.dayTemplates = [DayTemplate(id=old.id if old else new_id, name=name, meals=list(d.days[0]),
                                      createdAt=old.createdAt if old else now, uses=old.uses if old else 0)]
    else:
        old = next((t for t in s.weekTemplates if t.id == d.id), None) if d.id else None
        days = list(d.days) + [[] for _ in range(7 - len(d.days))]
        c.weekTemplates = [WeekTemplate(id=old.id if old else new_id, name=name, days=days[:7],
                                        createdAt=old.createdAt if old else now, uses=old.uses if old else 0)]
    return c


def delete_template(id: str) -> HealthChanges:
    c = HealthChanges()
    c.deleteTemplateIds = {id}
    return c


def overwrite_note(dates_: list[str], s: HealthState) -> str | None:
    """「11/23 已有 6 餐（2 餐已 Log），会全部替换，已 Log 的也会取消 Log。」; None when those days are empty."""
    ms = [m for m in s.meals if m.date in dates_]
    if not ms:
        return None
    logged = sum(1 for m in ms if m.is_logged)
    head = dates.short(dates_[0]) if len(dates_) == 1 else "这几天"
    return (f"{head} 已有 {len(ms)} 餐" + (f"（{logged} 餐已 Log）" if logged > 0 else "") + "，会全部替换"
            + ("，已 Log 的也会取消 Log。" if logged > 0 else "。"))


def _replace_day(date: str, meals: list[DayMeals], s: HealthState, c: HealthChanges) -> None:
    c.deleteMealIds |= {m.id for m in s.meals if m.date == date}
    for m in meals:
        c.meals.append(Meal(date=date, mealSession=m.mealSession, items=list(m.items), note=m.note))
    c.manualDietDays.add(date)


def apply_day(id: str, date: str, s: HealthState) -> HealthChanges:
    t = next((t for t in s.dayTemplates if t.id == id), None)
    if t is None:
        raise RuleError("找不到保存的一天")
    c = HealthChanges()
    _replace_day(date, t.meals, s, c)
    c.dayTemplates = [t.model_copy(deep=True, update={"uses": t.uses + 1})]
    return c


def apply_week(id: str, monday: str, s: HealthState) -> HealthChanges:
    t = next((t for t in s.weekTemplates if t.id == id), None)
    if t is None:
        raise RuleError("找不到保存的一周")
    c = HealthChanges()
    for i, day in enumerate(t.days[:7]):
        _replace_day(dates.adding(i, monday), day, s, c)
    c.weekTemplates = [t.model_copy(deep=True, update={"uses": t.uses + 1})]
    return c


def apply_meal(id: str, date: str, session: str, s: HealthState) -> HealthChanges:
    t = next((t for t in s.mealTemplates if t.id == id), None)
    if t is None:
        raise RuleError("找不到保存的一餐")
    c = HealthChanges()
    c.deleteMealIds = {meal_id(date, session)}
    c.meals = [Meal(date=date, mealSession=session, items=list(t.items))]
    c.manualDietDays = {date}
    c.mealTemplates = [t.model_copy(deep=True, update={"uses": t.uses + 1})]
    return c
