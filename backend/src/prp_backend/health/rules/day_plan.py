"""整天的饮食计划 (DayPlan.swift): edit every meal of a day at once, clear a day, delete one meal. Logged meals are
read only here (Undo them on the Diet page first)."""
from __future__ import annotations

from dataclasses import dataclass, field

from prp_backend.health.model import Macro, Meal, PortionItem, meal_id
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import RuleError, swift_double, swift_round, trim
from prp_backend.health.rules.diet import ZERO, add, kcal_text, macro_of, qty_error, qty_text, target
from prp_backend.health.state import HealthChanges, HealthState


@dataclass
class Row:
    ingredientId: str
    text: str                  # quantity as typed; empty = 适量


@dataclass
class Section:
    id: str                    # the meal id `date:session`
    session: str
    name: str
    logged: bool               # read only
    skipped: bool              # 「不吃」 (kept as it is)
    rows: list[Row] = field(default_factory=list)


@dataclass
class DayPlanDraft:
    date: str
    sections: list[Section]


def draft(date: str, state: HealthState) -> DayPlanDraft:
    secs = []
    for t in state.visible_meal_types:
        id = meal_id(date, t.id)
        m = next((m for m in state.meals if m.id == id), None)
        items = ((m.logged.items if m.logged else []) if m.is_logged else m.items) if m else []
        secs.append(Section(id, t.id, t.name, m.is_logged if m else False, bool(m and m.skipped is True and not m.is_logged),
                            [Row(it.ingredientId, qty_text(it.qty) if it.qty is not None else "") for it in items]))
    return DayPlanDraft(date, secs)


def items(rows: list[Row]) -> list[PortionItem] | None:
    """None when a quantity is not a number."""
    out = []
    for r in rows:
        t = trim(r.text).replace(",", ".").replace("，", ".")
        if not t:
            out.append(PortionItem(ingredientId=r.ingredientId, qty=None))
            continue
        v = swift_double(t)
        if v is None:
            return None
        out.append(PortionItem(ingredientId=r.ingredientId, qty=v))
    return out


def total(d: DayPlanDraft, state: HealthState) -> Macro | None:
    """The day as planned: logged meals by their recorded macro, the others from the rows."""
    s = ZERO
    for sec in d.sections:
        lg = next((m for m in state.meals if m.id == sec.id), None) if sec.logged else None
        if sec.logged and lg is not None and lg.logged is not None:
            m = lg.logged.macro
        elif sec.skipped:
            continue
        else:
            its = items(sec.rows)
            if its is None:
                return None
            m = macro_of(its, state)
        s = add(s, m)
    return s


def save(d: DayPlanDraft, state: HealthState) -> HealthChanges:
    """A section with rows becomes (or stays) a planned meal with those items; an emptied section's meal is deleted;
    empty sections without a meal create nothing. Logged meals are left alone; skipped ones keep 不吃."""
    c = HealthChanges()
    for sec in d.sections:
        if sec.logged:
            continue
        existing = next((m for m in state.meals if m.id == sec.id), None)
        its = items(sec.rows)
        if its is None:
            raise RuleError(f"{sec.name}：请输入大于 0、不超过 10000 的数量，或留空表示适量")
        for it in its:
            g = state.ingredient(it.ingredientId)
            if g is None:
                raise RuleError(f"{sec.name}：食材不存在：{it.ingredientId}")
            e = qty_error(it.qty, g.unit.kind)
            if e:
                raise RuleError(f"{sec.name}：{e}")
        if not its:
            if existing is not None:
                c.deleteMealIds.add(sec.id)
        elif existing is not None:
            if existing.items != its:
                c.meals.append(existing.model_copy(deep=True, update={"items": its}))
        else:
            c.meals.append(Meal(date=d.date, mealSession=sec.session, items=its))
    if not c.is_empty:
        c.manualDietDays = {d.date}
    return c


def _day_meals(date: str, state: HealthState) -> list[Meal]:
    shown = {t.id for t in state.visible_meal_types}
    return [m for m in state.meals if m.date == date and m.mealSession in shown]


def clear(date: str, state: HealthState) -> HealthChanges:
    """「清空」: every meal of the day that is not logged, in the shown 餐次 (hidden ones are left alone)."""
    c = HealthChanges()
    c.deleteMealIds = {m.id for m in _day_meals(date, state) if not m.is_logged}
    if c.deleteMealIds:
        c.manualDietDays = {date}
    return c


def clear_text(date: str, state: HealthState, today: str) -> tuple[str, str] | None:
    """The confirmation; None when there is nothing to clear."""
    day = _day_meals(date, state)
    n = sum(1 for m in day if not m.is_logged)
    if n == 0:
        return None
    kept = [t.name for t in state.visible_meal_types if any(m.mealSession == t.id and m.is_logged for m in day)]
    title = f"清空{'今天' if date == today else f' {dates.short(date)} '}的计划？"
    msg = f"删除这天所有没 Log 的餐（{n} 餐）。" + (f"已 Log 的 {'、'.join(kept)} 保留；" if kept else "") + "当天 macro 目标不变。"
    return title, msg


def delete_meal(id: str, state: HealthState) -> HealthChanges:
    """单餐「删除」: back to 「没有」."""
    m = next((m for m in state.meals if m.id == id), None)
    if m is None:
        raise RuleError("找不到这一餐")
    if m.is_logged:
        raise RuleError("已记录的餐需先 Undo")
    c = HealthChanges()
    c.deleteMealIds = {id}
    c.manualDietDays = {m.date}
    return c


@dataclass
class DayPlanSummary:
    kcal: str                  # 「2,610」, 「—」 while a quantity is not a number
    target: str                # 「/ 2,650 kcal」, empty without a target
    pcf: str                   # 「P 196 / 200 · C 280 / 283 · F 78 / 80」


def summary(d: DayPlanDraft, state: HealthState) -> DayPlanSummary:
    """「计划合计 / 当日目标」."""
    t = target(d.date, state)
    tm = t.macro if t is not None else None
    goal = f"/ {kcal_text(tm.kcal)} kcal" if tm is not None else ""
    m = total(d, state)
    if m is None:
        return DayPlanSummary("—", goal, "")
    def part(k: str, v: float, goal: float | None) -> str:
        return f"{k} {int(swift_round(v))}" + (f" / {int(swift_round(goal))}" if goal is not None else "")
    return DayPlanSummary(kcal_text(m.kcal), goal, " · ".join([
        part("P", m.protein, tm.protein if tm else None), part("C", m.carb, tm.carb if tm else None),
        part("F", m.fat, tm.fat if tm else None)]))
