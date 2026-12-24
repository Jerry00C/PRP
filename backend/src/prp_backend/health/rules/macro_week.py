"""一周热量 (MacroWeek.swift): a week of targets as one table, saved once; weeks saved by name and added to another."""
from __future__ import annotations

from dataclasses import dataclass, replace

from prp_backend.health.model import DailyMacroTarget, Macro, MacroWeekTemplate
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import RuleError, count, swift_double, swift_round, trim
from prp_backend.health.rules.diet import kcal
from prp_backend.health.rules.foods import BAD_MACRO, MacroInput, macro
from prp_backend.health.state import HealthChanges, HealthState

WD = ["一", "二", "三", "四", "五", "六", "日"]


@dataclass
class MacroWeekRow:
    date: str
    label: str                 # 「一 7」
    values: list[str]          # kcal, P, C, F as typed
    own: bool                  # had its own target when loaded


@dataclass
class MacroWeekDraft:
    monday: str
    rows: list[MacroWeekRow]


def text(m: Macro) -> list[str]:
    return [str(int(swift_round(v))) for v in (m.kcal, m.protein, m.carb, m.fat)]


def draft(monday: str, s: HealthState) -> MacroWeekDraft:
    rows = []
    for i in range(7):
        d = dates.adding(i, monday)
        own = next((t for t in s.dayTargets if t.date == d), None)
        m = own.macro if own else s.macroTarget.macro if s.macroTarget else None
        rows.append(MacroWeekRow(d, f"{WD[i]} {int(d[-2:])}", text(m) if m else ["", "", "", ""], own is not None))
    return MacroWeekDraft(monday, rows)


def _input(r: MacroWeekRow) -> MacroInput:
    v = [swift_double(trim(x)) for x in r.values]
    return MacroInput(kcal=v[0], protein=v[1], carb=v[2], fat=v[3])


def row_warning(r: MacroWeekRow) -> str | None:
    """A row whose P/C/F are far (> 8 %) from its kcal."""
    i = _input(r)
    if i.kcal is None or not i.kcal > 0:
        return None
    e = kcal(i.protein or 0, i.carb or 0, i.fat or 0)
    return f"P/C/F ≈ {int(swift_round(e))} kcal" if abs(e - i.kcal) / i.kcal > 0.08 else None


def use_total(d: MacroWeekDraft, s: HealthState) -> MacroWeekDraft:
    v = text(s.macroTarget.macro) if s.macroTarget else ["", "", "", ""]
    return replace(d, rows=[replace(r, values=list(v)) for r in d.rows])


def copy_monday(d: MacroWeekDraft) -> MacroWeekDraft:
    return replace(d, rows=[d.rows[0]] + [replace(r, values=list(d.rows[0].values)) for r in d.rows[1:]])


def _macro(r: MacroWeekRow) -> Macro:
    m = macro(_input(r))
    if m is None:
        raise RuleError(f"{r.label}：{BAD_MACRO}")
    return m


def save(d: MacroWeekDraft, s: HealthState) -> HealthChanges:
    """One save for the 7 days: a day equal to the total has no own target."""
    c = HealthChanges()
    for r in d.rows:
        m = _macro(r)
        if s.macroTarget and text(s.macroTarget.macro) == text(m):
            if any(t.date == r.date for t in s.dayTargets):
                c.deleteDayTargetDates.add(r.date)
        else:
            note = next((t.note for t in s.dayTargets if t.date == r.date), None)
            c.dayTargets.append(DailyMacroTarget(date=r.date, macro=m, note=note))
    return c


def save_template(d: MacroWeekDraft, name: str, s: HealthState, new_id: str, now: str) -> HealthChanges:
    name = trim(name)
    if not name or count(name) > 40:
        raise RuleError("请输入名字")
    days = []
    for r in d.rows:
        m = _macro(r)
        days.append(None if s.macroTarget and text(s.macroTarget.macro) == text(m) else m)
    c = HealthChanges()
    c.macroWeekTemplates = [MacroWeekTemplate(id=new_id, name=name, days=days, createdAt=now)]
    return c


def apply(id: str, monday: str, s: HealthState) -> HealthChanges:
    t = next((t for t in s.macroWeekTemplates if t.id == id), None)
    if t is None:
        raise RuleError("找不到保存的周")
    c = HealthChanges()
    for i in range(7):
        d = dates.adding(i, monday)
        m = t.days[i] if i < len(t.days) else None
        if m is not None:
            c.dayTargets.append(DailyMacroTarget(date=d, macro=m))
        elif any(x.date == d for x in s.dayTargets):
            c.deleteDayTargetDates.add(d)
    c.macroWeekTemplates = [t.model_copy(deep=True, update={"uses": t.uses + 1})]
    return c


def delete_template(id: str) -> HealthChanges:
    c = HealthChanges()
    c.deleteTemplateIds = {id}
    return c


def rename(id: str, name: str, s: HealthState) -> HealthChanges:
    t = next((t for t in s.macroWeekTemplates if t.id == id), None)
    if t is None:
        raise RuleError("找不到保存的周")
    name = trim(name)
    if not name or count(name) > 40:
        raise RuleError("请输入名字")
    c = HealthChanges()
    c.macroWeekTemplates = [t.model_copy(deep=True, update={"name": name})]
    return c
