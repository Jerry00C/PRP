"""Diet and macro targets (Diet.swift DietRules). Macros always come from the ingredient library:
kcal = P×4 + C×4 + F×9."""
from __future__ import annotations

import datetime as _dt
import math
from dataclasses import dataclass

from prp_backend.health.model import (Ingredient, IngredientCategory, LoggedMeal, Macro, MacroTag, Meal, MealStatus,
                                      PortionItem, UnitKind, meal_id)
from prp_backend.health.rules.common import RuleError, plain, swift_round
from prp_backend.health.state import HealthChanges, HealthState

MAX_QTY = 10000.0


def kcal(protein: float, carb: float, fat: float) -> float:
    return protein * 4 + carb * 4 + fat * 9


def kcal_matches(m: Macro) -> bool:
    """Imported ingredients must satisfy the formula within ±1 kcal."""
    return abs(kcal(m.protein, m.carb, m.fat) - m.kcal) <= 1


def macro_of(items: list[PortionItem], state: HealthState) -> Macro:
    p = c = f = 0.0
    for it in items:
        g = state.ingredient(it.ingredientId)
        if it.qty is None or g is None:                 # 适量 → no macro
            continue
        k = it.qty / 100 if g.unit.kind == UnitKind.per100g else it.qty
        p += g.macro.protein * k
        c += g.macro.carb * k
        f += g.macro.fat * k
    return Macro(kcal=kcal(p, c, f), protein=p, carb=c, fat=f)


def add(a: Macro, b: Macro) -> Macro:
    return Macro(kcal=a.kcal + b.kcal, protein=a.protein + b.protein, carb=a.carb + b.carb, fat=a.fat + b.fat)


ZERO = Macro(kcal=0, protein=0, carb=0, fat=0)


def meals_on(date: str, state: HealthState) -> list[Meal]:
    return [m for m in state.meals if m.date == date]


def planned_total(date: str, state: HealthState) -> Macro:
    """The day's plan (meals not skipped)."""
    t = ZERO
    for m in meals_on(date, state):
        if m.skipped is not True:
            t = add(t, macro_of(m.items, state))
    return t


def logged_total(date: str, state: HealthState) -> Macro:
    """Only logged meals count as intake (the macro stored when it was logged)."""
    t = ZERO
    for m in meals_on(date, state):
        if m.logged is not None:
            t = add(t, m.logged.macro)
    return t


@dataclass
class DayTarget:
    macro: Macro
    isDaily: bool


def target(date: str, state: HealthState) -> DayTarget | None:
    """当天目标 = the day's own target, else the total target."""
    d = next((x for x in state.dayTargets if x.date == date), None)
    if d is not None:
        return DayTarget(d.macro, True)
    return DayTarget(state.macroTarget.macro, False) if state.macroTarget else None


def tags(g: Ingredient) -> list[MacroTag]:
    """macroTags when set; otherwise the largest calorie share; 0 kcal → none."""
    if g.macroTags:
        return list(g.macroTags)
    m = g.macro
    if not (m.kcal > 0 or m.protein > 0 or m.carb > 0 or m.fat > 0):
        return []
    best = (MacroTag.carb, m.carb * 4)                  # ties keep carb
    for x in ((MacroTag.protein, m.protein * 4), (MacroTag.carb, m.carb * 4), (MacroTag.fat, m.fat * 9)):
        if x[1] > best[1]:
            best = x
    return [best[0]]


@dataclass
class PickerGroup:
    title: str
    items: list[Ingredient]


def picker_groups(state: HealthState) -> list[PickerGroup]:
    """Add-ingredient picker: 碳水 / 蛋白质 / 脂肪 / 其他 (foods without tags) / 补剂."""
    foods = [g for g in state.ingredients if g.category == IngredientCategory.food]
    def with_(t: MacroTag) -> list[Ingredient]:
        return [g for g in foods if t in tags(g)]
    return [PickerGroup("碳水", with_(MacroTag.carb)), PickerGroup("蛋白质", with_(MacroTag.protein)),
            PickerGroup("脂肪", with_(MacroTag.fat)), PickerGroup("其他", [g for g in foods if not tags(g)]),
            PickerGroup("补剂", [g for g in state.ingredients if g.category == IngredientCategory.supplement])]


def qty_valid(q: float | None, kind: UnitKind) -> bool:
    """None = 适量. g > 0; 个 whole; scoop multiples of 0.5; all ≤ 10000."""
    if q is None:
        return True
    if not (math.isfinite(q) and 0 < q <= MAX_QTY):
        return False
    if kind == UnitKind.piece:
        return q == swift_round(q)
    if kind == UnitKind.scoop:
        return q * 2 == swift_round(q * 2)
    return True


QTY_MESSAGE = {UnitKind.per100g: "g 的数量需大于 0", UnitKind.piece: "个 的数量需为整数", UnitKind.scoop: "scoop 只能是 0.5 的倍数"}


def qty_error(q: float | None, kind: UnitKind) -> str | None:
    if q is None:
        return None
    if not (q > 0 and q <= MAX_QTY):
        return "请输入大于 0、不超过 10000 的数量，或留空表示适量"
    return None if qty_valid(q, kind) else QTY_MESSAGE[kind]


def default_qty(g: Ingredient) -> float:
    return 100 if g.unit.kind == UnitKind.per100g else 1


def timestamp(epoch: float, tz: str) -> str:
    """「2026-11-24T08:00:00+09:00」 (whole seconds; UTC → 「Z」)."""
    from zoneinfo import ZoneInfo
    d = _dt.datetime.fromtimestamp(math.floor(epoch), ZoneInfo(tz))
    s = d.isoformat(timespec="seconds")
    return s[:-6] + "Z" if s.endswith("+00:00") else s


def _meal(id: str, state: HealthState) -> Meal | None:
    return next((m for m in state.meals if m.id == id), None)


def _logged(m: Meal, items: list[PortionItem], state: HealthState, now: str) -> Meal:
    return m.model_copy(deep=True, update={"status": MealStatus.logged,
                                           "logged": LoggedMeal(items=items, macro=macro_of(items, state), loggedAt=now)})


def log(id: str, state: HealthState, today: str, now: str) -> HealthChanges:
    """Log ✓ (the planned items). `now` is the user's local time stamp."""
    m = _meal(id, state)
    if m is None:
        raise RuleError("找不到这一餐")
    if m.date > today:
        raise RuleError("还没到这一天，可以先编辑草稿")
    if not m.items:
        raise RuleError("请先添加食材")
    c = HealthChanges()
    c.meals = [_logged(m, m.items, state, now)]
    return c


def undo(id: str, state: HealthState) -> HealthChanges:
    c = HealthChanges()
    m = _meal(id, state)
    if m is not None:
        c.meals = [m.model_copy(deep=True, update={"status": MealStatus.planned, "logged": None})]
    return c


def toggle_skip(id: str, state: HealthState) -> HealthChanges:
    """不吃 / 恢复."""
    m = _meal(id, state)
    if m is None:
        raise RuleError("找不到这一餐")
    if m.is_logged:
        raise RuleError("已记录的餐需先 Undo")
    c = HealthChanges()
    c.meals = [m.model_copy(deep=True, update={"skipped": None if m.skipped is True else True})]
    c.manualDietDays = {m.date}
    return c


def arrange(date: str, session: str, state: HealthState) -> HealthChanges:
    """「＋ 安排」 on a slot without a record: an empty planned meal."""
    c = HealthChanges()
    if _meal(meal_id(date, session), state) is None:
        c.meals = [Meal(date=date, mealSession=session, items=[])]
        c.manualDietDays = {date}
    return c


def save(id: str, items: list[PortionItem], log_it: bool, state: HealthState, today: str, now: str) -> HealthChanges:
    """Editor: Save draft (planned items) or Log / Update log (items and logged)."""
    m = _meal(id, state)
    if m is None:
        raise RuleError("找不到这一餐")
    if log_it and m.date > today:
        raise RuleError("还没到这一天，可以先编辑草稿")
    if not items:
        raise RuleError("至少保留一种食材")
    for it in items:
        g = state.ingredient(it.ingredientId)
        if g is None:
            raise RuleError(f"食材不存在：{it.ingredientId}")
        e = qty_error(it.qty, g.unit.kind)
        if e:
            raise RuleError(e)
    m = m.model_copy(deep=True, update={"items": list(items)})
    if log_it:
        m = _logged(m, list(items), state, now)
    c = HealthChanges()
    c.meals = [m]
    if not log_it:
        c.manualDietDays = {m.date}                    # a logged meal is never replaced by an import
    return c


# MARK: text used by several pages

def kcal_text(v: float) -> str:
    """「2,553」."""
    return f"{int(swift_round(v)):,}"


def qty_text(q: float | None) -> str:
    return plain(swift_round(q * 100) / 100) if q is not None else "适量"


UNIT_TEXT = {UnitKind.per100g: "g", UnitKind.piece: "个", UnitKind.scoop: "scoop"}
