"""What a changed row says, in Chinese, for the 「待确认」 page: a title and one line per detail that a person would
check before approving (「鸡胸 200 g」). The App shows these lines as they are, before and after."""
from __future__ import annotations

import datetime as _dt
from typing import Any
from zoneinfo import ZoneInfo

from prp_backend import rows
from prp_backend.health import model as M
from prp_backend.health.rules.fmt import TrainFormat, hold, n
from prp_backend.health.state import HealthState
from prp_backend.mind import model as MM

TYPES = {"weight": "力量", "run": "跑步", "yoga": "瑜伽"}
SWIFT_EPOCH = 978_307_200.0


def _macro(m: M.Macro) -> str:
    return f"{n(m.kcal)} kcal · P {n(m.protein)} · C {n(m.carb)} · F {n(m.fat)}"


class Describer:
    """Texts for the rows of one state (the one before, or the one after)."""

    def __init__(self, module: str, stored: list[Any], fmt: TrainFormat):
        data = [{"kind": r.kind, "id": r.id, "payload": r.payload} for r in stored]
        self.module, self.fmt = module, fmt
        self.health = rows.health_load(data).state if module == "health" else HealthState()
        self.moods = {m.id: m.name for m in rows.mind_load(data).moods} if module == "mind" else {}

    def _exercise(self, id: str) -> str:
        h = self.health
        e = next((x for x in h.exercises if x.id == id), None)
        if e is None:
            return id
        c = next((x for x in h.categories if x.id == e.categoryId), None)
        return f"{c.name} · {e.name}" if c else e.name

    def _portion(self, p: M.PortionItem) -> str:
        i = self.health.ingredient(p.ingredientId)
        if i is None:
            return p.ingredientId
        unit = {"per100g": "g", "piece": "个", "scoop": "scoop"}[i.unit.kind.value]
        return f"{i.name} {n(p.qty)} {unit}" if p.qty is not None else f"{i.name} 适量"

    def _record(self, a: Any) -> str:
        if isinstance(a, M.RunRecord):
            km = f" · {n(a.distanceKm)} km" if a.distanceKm is not None else ""
            return f"跑了 {hold(a.durationSec)}{km}"
        if isinstance(a, M.TimedRecord):
            return "做了 " + " / ".join(hold(s.seconds) for s in a.sets)
        return "做了 " + " / ".join(
            f"{n(s.reps)} 次" + (f" × {self.fmt.weight(s.weightKg)}" if s.weightKg > 0 else "") for s in a.sets)

    def title(self, x: Any) -> str:
        h = self.health
        if isinstance(x, M.Meal):
            return f"{x.date} {h.meal_name(x.mealSession)}"
        if isinstance(x, M.TrainingSession):
            return f"{x.date} {x.title or TYPES[x.type.value]}"
        if isinstance(x, M.Workout):
            s = h.session(x.sessionId)
            what = self._exercise(x.exerciseId) if x.exerciseId else \
                next((g.name for g in h.supersets if g.id == x.supersetExerciseId), "超级组")
            return " ".join(t for t in (s.date if s else "", what) if t)
        if isinstance(x, M.DailyMacroTarget):
            return x.date
        if isinstance(x, M.MacroTarget):
            return "每天"
        if isinstance(x, M.Exercise):
            return self._exercise(x.id)
        if isinstance(x, MM.MindEntry):
            return x.date
        return getattr(x, "name", None) or getattr(x, "title", None) or ""

    def lines(self, x: Any) -> list[str]:
        out: list[str] = []
        if isinstance(x, M.Meal):
            if x.skipped is True:
                out.append("不吃")
            if x.is_logged:
                out.append("已吃")
            items = x.logged.items if x.logged is not None else x.items
            out += [self._portion(p) for p in items]
            if x.logged is not None:
                out.append(_macro(x.logged.macro))
        elif isinstance(x, M.TrainingSession):
            out.append(TYPES[x.type.value])
            if x.plannedStart:
                out.append(f"{x.plannedStart} 开始")
            if x.plannedMin is not None:
                out.append(f"计划 {x.plannedMin} min")
            if x.video is not None:
                out.append(x.video.title or x.video.url)
            if x.status != M.SessionStatus.planned:
                out.append({"inProgress": "进行中", "done": "已完成"}[x.status.value])
            if x.note:
                out.append(f"备注：{x.note}")
        elif isinstance(x, M.Workout):
            e = next((v for v in self.health.exercises if v.id == x.exerciseId), None)
            if e is not None:
                out.append(self.fmt.setting(e.setting))
            if x.status.value == "skipped":
                out.append("跳过")
            out += [self._record(a) for a in x.actual or []]
        elif isinstance(x, M.Exercise):
            out.append(self.fmt.setting(x.setting))
        elif isinstance(x, (M.DailyMacroTarget, M.MacroTarget)):
            out.append(_macro(x.macro))
            if getattr(x, "note", None):
                out.append(f"备注：{x.note}")
        elif isinstance(x, M.Ingredient):
            out.append(f"每 {x.unit.kind.label}：{_macro(x.macro)}")
        elif isinstance(x, MM.MindEntry):
            at = _dt.datetime.fromtimestamp(x.at + SWIFT_EPOCH, ZoneInfo(x.timeZone))
            out.append(f"{self.moods.get(x.moodId, x.moodId)} · {at:%H:%M}")
            if x.text:
                out.append(x.text)
        return out

    def describe(self, kind: str, id: str, payload: Any) -> tuple[str, list[str]]:
        x = rows.decode(self.module, kind, id, payload)
        return self.title(x), self.lines(x)
