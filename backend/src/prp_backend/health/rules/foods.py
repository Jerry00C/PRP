"""Mine → 食物 and 目标 (MineFoodsGoals.swift)."""
from __future__ import annotations

from dataclasses import dataclass, field

from prp_backend.health.model import (DailyMacroTarget, Ingredient, IngredientCategory, IngredientUnit, Macro, MacroTag,
                                      MacroTarget, UnitKind)
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import RuleError, count, plain, prefix, swift_round, trim
from prp_backend.health.rules.diet import kcal, kcal_text, tags, target
from prp_backend.health.state import HealthChanges, HealthState

CUSTOM_PREFIX = "ing_"                 # made in the App; imported ones are read-only
UNIT_LABEL = {UnitKind.per100g: "100 g", UnitKind.piece: "1 个", UnitKind.scoop: "1 scoop"}


def is_custom(id: str) -> bool:
    return id.startswith(CUSTOM_PREFIX)


@dataclass
class FoodCounts:
    food: int
    supplement: int
    carb: int
    protein: int
    fat: int


@dataclass
class FoodRow:
    id: str
    name: str
    tags: list[MacroTag]
    custom: bool
    detail: str
    kcal: str


@dataclass
class FoodDraft:
    """The food dialog. kcal is not typed: it is P×4 + C×4 + F×9."""
    name: str
    category: IngredientCategory
    unit: UnitKind
    protein: float | None
    carb: float | None
    fat: float | None
    tags: list[MacroTag] = field(default_factory=list)
    id: str | None = None

    @property
    def kcal(self) -> float | None:
        if self.protein is None or self.carb is None or self.fat is None:
            return None
        return swift_round(kcal(self.protein, self.carb, self.fat) * 10) / 10


@dataclass
class MacroInput:
    kcal: float | None = None
    protein: float | None = None
    carb: float | None = None
    fat: float | None = None


def food_counts(state: HealthState) -> FoodCounts:
    foods = [g for g in state.ingredients if g.category == IngredientCategory.food]
    def n(t: MacroTag) -> int:
        return sum(1 for g in foods if t in tags(g))
    return FoodCounts(len(foods), len(state.ingredients) - len(foods), n(MacroTag.carb), n(MacroTag.protein), n(MacroTag.fat))


def food_rows(state: HealthState, category: IngredientCategory, tag: MacroTag | None, query: str) -> list[FoodRow]:
    q = trim(query).lower()
    out = []
    for g in state.ingredients:
        if g.category != category or not (tag is None or category == IngredientCategory.supplement or tag in tags(g)):
            continue
        if q and q not in g.name.lower():
            continue
        m = g.macro
        out.append(FoodRow(g.id, g.name, tags(g) if g.category == IngredientCategory.food else [], is_custom(g.id),
                           f"每 {g.unit.label} · P {plain(m.protein)} · C {plain(m.carb)} · F {plain(m.fat)}", plain(m.kcal)))
    return out


def save_food(d: FoodDraft, state: HealthState, new_id: str) -> HealthChanges:
    if d.id is not None and not is_custom(d.id):
        raise RuleError("内置食物仅供查看")
    name = trim(d.name)
    if not name or count(name) > 40:
        raise RuleError("请输入名称")
    p, c, f, k = d.protein, d.carb, d.fat, d.kcal
    if p is None or c is None or f is None or not all(0 <= x <= 100 for x in (p, c, f)) or k is None or k > 1000:
        raise RuleError("请填写有效的营养数值")
    ch = HealthChanges()
    ch.ingredients = [Ingredient(id=d.id or new_id, name=name, category=d.category,
                                 unit=IngredientUnit(kind=d.unit, label=UNIT_LABEL[d.unit]),
                                 macro=Macro(kcal=k, protein=p, carb=c, fat=f),
                                 macroTags=list(d.tags) if d.category == IngredientCategory.food and d.tags else None)]
    return ch


def delete_food(id: str, state: HealthState) -> HealthChanges:
    if not is_custom(id):
        raise RuleError("内置食物仅供查看")
    used = any(any(it.ingredientId == id for it in m.items) or any(it.ingredientId == id for it in (m.logged.items if m.logged else []))
               for m in state.meals)
    if used:
        raise RuleError("该食物正在计划或记录中使用，无法删除")
    c = HealthChanges()
    c.deleteIngredientIds = {id}
    return c


# MARK: 目标

def macro(i: MacroInput) -> Macro | None:
    if i.kcal is None or i.protein is None or i.carb is None or i.fat is None:
        return None
    if not 0 <= i.kcal <= 10000 or not all(0 <= x <= 1500 for x in (i.protein, i.carb, i.fat)):
        return None
    return Macro(kcal=i.kcal, protein=i.protein, carb=i.carb, fat=i.fat)


BAD_MACRO = "请填写有效的 kcal / 蛋白质 / 碳水 / 脂肪"


def save_total_target(i: MacroInput) -> HealthChanges:
    m = macro(i)
    if m is None:
        raise RuleError(BAD_MACRO)
    c = HealthChanges()
    c.macroTarget = MacroTarget(macro=m)
    return c


def target_hint(i: MacroInput) -> str:
    """「P/C/F 合计 ≈ 2650 kcal · 与 kcal 一致」 (warns beyond 8 %)."""
    if i.protein is None and i.carb is None and i.fat is None and i.kcal is None:
        return "按 4 / 4 / 9 kcal 每克换算"
    e = kcal(i.protein or 0, i.carb or 0, i.fat or 0)
    k = i.kcal or 0
    off = abs(e - k) / k if k > 0 else 0
    return f"P/C/F 合计 ≈ {int(swift_round(e))} kcal" + (
        f" · 与 kcal 相差 {int(swift_round(abs(e - k)))}，请检查" if off > 0.08 else " · 与 kcal 一致")


@dataclass
class SplitPart:
    tag: MacroTag
    share: float
    text: str


def split(m: Macro) -> list[SplitPart]:
    """Calorie split bar: 蛋白质 / 碳水 / 脂肪."""
    e = [(MacroTag.protein, "蛋白质", m.protein * 4), (MacroTag.carb, "碳水", m.carb * 4), (MacroTag.fat, "脂肪", m.fat * 9)]
    total = max(1, e[0][2] + e[1][2] + e[2][2])
    return [SplitPart(t, v / total, f"{label} {int(swift_round(v / total * 100))}%") for t, label, v in e]


def save_day_target(date: str, i: MacroInput, note: str, state: HealthState) -> HealthChanges:
    m = macro(i)
    if m is None:
        raise RuleError(BAD_MACRO)
    n = prefix(trim(note), 30)
    c = HealthChanges()
    c.dayTargets = [DailyMacroTarget(date=date, macro=m, note=n or None)]
    return c


def clear_day_target(date: str) -> HealthChanges:
    """恢复默认."""
    c = HealthChanges()
    c.deleteDayTargetDates = {date}
    return c


def own_day_count(state: HealthState, today: str) -> int:
    """「N 天单独设定」 from today on."""
    return sum(1 for t in state.dayTargets if t.date >= today)


@dataclass
class GoalRow:
    date: str
    day: str
    weekday: str
    kcal: str
    detail: str
    own: bool


def goal_rows(week_start: str, state: HealthState, today: str) -> list[GoalRow]:
    wd = ["一", "二", "三", "四", "五", "六", "日"]
    out = []
    for i in range(7):
        d = dates.adding(i, week_start)
        own = next((t for t in state.dayTargets if t.date == d), None)
        t = target(d, state)
        r = lambda v: str(int(swift_round(v)))  # noqa: E731
        detail = (f"P {r(t.macro.protein)} · C {r(t.macro.carb)} · F {r(t.macro.fat)}" + (f" · {own.note}" if own and own.note else "")) \
            if t else "未设定"
        out.append(GoalRow(d, str(int(d[-2:])), f"周{wd[dates.weekday(d) - 1]}" + (" · 今天" if d == today else ""),
                           f"{kcal_text(t.macro.kcal)} kcal" if t else "—", detail, own is not None))
    return out
