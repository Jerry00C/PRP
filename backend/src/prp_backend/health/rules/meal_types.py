"""餐次设置 (MealTypes.swift): the six built-in ones can be renamed, hidden and moved, not deleted; custom ones can
be added, deleted while unused, hidden once used. Names 1–12 characters, unique (case ignored)."""
from __future__ import annotations

from dataclasses import dataclass

from prp_backend.health.model import MealType, default_meal_name
from prp_backend.health.rules.common import RuleError, count, prefix, trim_nl
from prp_backend.health.state import HealthChanges, HealthState

MAX_NAME = 12
_SHORT = {"wakeup": "起", "breakfast": "早", "lunch": "午", "preWorkout": "练前", "postWorkout": "练后"}


@dataclass
class MealTypeRow:
    id: str
    name: str
    hidden: bool
    builtIn: bool
    canDelete: bool            # custom and never used by a meal


def rows(state: HealthState) -> list[MealTypeRow]:
    used = {m.mealSession for m in state.meals}
    return [MealTypeRow(t.id, t.name, t.is_hidden, t.is_built_in, not t.is_built_in and t.id not in used)
            for t in state.meal_type_list]


def _save(lst: list[MealType]) -> HealthChanges:
    c = HealthChanges()
    c.mealTypes = [MealType(id=t.id, name=t.name, order=i, hidden=t.is_hidden, builtIn=True if t.is_built_in else None)
                   for i, t in enumerate(lst)]
    return c


def _name(raw: str, except_id: str | None, lst: list[MealType]) -> str:
    n = trim_nl(raw)
    if not n:
        raise RuleError("请输入餐次名称")
    if count(n) > MAX_NAME:
        raise RuleError(f"餐次名称最多 {MAX_NAME} 字")
    if any(t.id != except_id and t.name.lower() == n.lower() for t in lst):
        raise RuleError(f"已有同名餐次：{n}")
    return n


def _index(id: str, lst: list[MealType]) -> int:
    i = next((i for i, t in enumerate(lst) if t.id == id), None)
    if i is None:
        raise RuleError("找不到这个餐次")
    return i


def add(name: str, state: HealthState, new_id: str) -> HealthChanges:
    lst = state.meal_type_list
    n = _name(name, None, lst)
    return _save(lst + [MealType(id=new_id, name=n, order=len(lst), hidden=False)])


def rename(id: str, name: str, state: HealthState) -> HealthChanges:
    lst = state.meal_type_list
    i = _index(id, lst)
    n = _name(name, id, lst)
    if lst[i].name == n:
        return HealthChanges()
    lst[i] = lst[i].model_copy(update={"name": n})
    return _save(lst)


def set_hidden(id: str, hidden: bool, state: HealthState) -> HealthChanges:
    lst = state.meal_type_list
    i = _index(id, lst)
    if hidden and not lst[i].is_hidden and sum(1 for t in lst if not t.is_hidden) == 1:
        raise RuleError("至少保留一个显示的餐次")
    lst[i] = lst[i].model_copy(update={"hidden": hidden})
    return _save(lst)


def reorder(ids: list[str], state: HealthState) -> HealthChanges:
    """The new order of ids (as dragged); ids not listed keep their relative order at the end."""
    lst = state.meal_type_list
    out = [t for id in ids for t in [next((t for t in lst if t.id == id), None)] if t is not None]
    return _save(out + [t for t in lst if t.id not in ids])


def delete(id: str, state: HealthState) -> HealthChanges:
    lst = state.meal_type_list
    t = lst[_index(id, lst)]
    if t.is_built_in:
        raise RuleError("内置餐次不能删除，可以隐藏")
    if any(m.mealSession == id for m in state.meals):
        raise RuleError(f"「{t.name}」已有记录，不能删除，可以隐藏")
    if not t.is_hidden and sum(1 for x in lst if not x.is_hidden) == 1:
        raise RuleError("至少保留一个显示的餐次")
    return _save([x for x in lst if x.id != id])


def short(session: str, state: HealthState) -> str:
    """The widget's 「早 · 午 已记」: built-in ones under their default name keep 起 / 早 / 午 / 练前 / 练后 / 晚; renamed and
    custom ones use their first character."""
    name = state.meal_name(session)
    d = default_meal_name(session)
    if d is not None and d == name:
        return _SHORT.get(session, "晚")
    return prefix(name, 1)
