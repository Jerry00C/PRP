"""The Health part of the home-screen widget (SnapshotBuilder.swift): the day's training card, the day's diet (logged
meals against the target) and tomorrow's plan and targets. The App adds 钱袋 and the mood and writes the App Group file."""
from __future__ import annotations

from dataclasses import dataclass
from urllib.parse import quote

from prp_backend.health.model import CategoryType, RunSetting, SessionStatus, SetsRepsSetting, TimedSetting
from prp_backend.health.rules import dates, diet, meal_types
from prp_backend.health.rules.board import estimated_seconds
from prp_backend.health.rules.common import plain, swift_round
from prp_backend.health.rules.fmt import TrainFormat, hold, range_text, rest
from prp_backend.health.state import HealthState

TYPE_CN = {CategoryType.weight: "力量", CategoryType.yoga: "瑜伽", CategoryType.run: "跑步"}


@dataclass
class Exercise:
    name: str
    sets: str                       # 「3 × 10 · 40 kg」


@dataclass
class Train:
    date: str
    title: str
    type: str                       # weight / yoga / run
    minutes: int | None
    muscles: list[str] | None
    exercises: list[Exercise]
    deeplink: str
    done: bool


@dataclass
class Diet:
    mealsLogged: list[str]          # 餐次 ids, in the 餐次 order
    mealsShort: list[str]           # 「起 · 早」
    kcal: float
    kcalTarget: float | None
    protein: list[float | None]     # [eaten, target]
    carb: list[float | None]
    fat: list[float | None]
    deeplink: str


@dataclass
class Tomorrow:
    date: str
    train: Train | None
    kcalTarget: float | None
    protein: float | None
    carb: float | None
    fat: float | None


@dataclass
class HealthPart:
    train: Train | None
    diet: Diet
    tomorrow: Tomorrow


def session_link(session_id: str) -> str:
    return "prp://health/session/" + quote(session_id, safe="/:@!$&'()*+,;=-._~")


DIET_LINK = "prp://health/diet/today"


def sets_text(setting, f: TrainFormat) -> str:
    """「3 × 10 · 40 kg」「3 × 8–12 · 自重」「3 × 30s/侧」「5 min」(one timed set)「3 段 · 30 min」; no weight yet → left out."""
    if isinstance(setting, SetsRepsSetting):
        reps = f"{setting.sets} × {range_text(setting.reps, setting.repsMax)}" + ("/侧" if setting.perSide else "")
        if setting.bodyweight:
            return reps + " · 自重"
        return reps + " · " + f.weight(setting.weightKg) if setting.weightKg > 0 else reps
    if isinstance(setting, TimedSetting):
        sec = setting.sets[0].seconds if setting.sets else 0
        side = "/侧" if setting.perSide else ""
        return hold(sec) + side if len(setting.sets) == 1 else f"{len(setting.sets)} × {rest(sec)}{side}"
    return f"{len(setting.segments)} 段 · {plain(sum(g.minutes for g in setting.segments))} min"


def train(h: HealthState, date: str, f: TrainFormat) -> Train | None:
    """The first session of the day not done yet; when all are done the last one (done); none → None (今天休息)."""
    ss = sorted((s for s in h.sessions if s.date == date), key=lambda s: (s.order, s.id))
    s = next((s for s in ss if s.status != SessionStatus.done), ss[-1] if ss else None)
    if s is None:
        return None
    ws = sorted((w for w in h.workouts if w.sessionId == s.id), key=lambda w: (w.order, w.id))
    title, done, link = s.title if s.title is not None else TYPE_CN[s.type], s.status == SessionStatus.done, session_link(s.id)

    muscles: list[str] = []
    for w in ws:
        ss_ = h.superset(w.supersetExerciseId) if w.supersetExerciseId else None
        ids = ss_.exerciseIds if ss_ is not None else ([w.exerciseId] if w.exerciseId else [])
        for i in ids:
            x = h.exercise(i)
            c = h.category(x.categoryId) if x else None
            for m in (c.targetMuscle if c else []):
                if m not in muscles:
                    muscles.append(m)
    if s.type == CategoryType.yoga:
        v = s.video
        return Train(date, title, s.type.value, v.durationMin if v else s.plannedMin, None,
                     [Exercise(v.title, f"{v.durationMin} min")] if v else [], link, done)
    first = h.exercise(ws[0].exerciseId) if ws and ws[0].exerciseId else None
    if s.type == CategoryType.run and first is not None and isinstance(first.setting, RunSetting):
        segs = first.setting.segments
        rows = [Exercise(g.name, f"{range_text(g.minutes, g.minutesMax)}′ · {f.segment_target(g)}") for g in segs[:3]]
        minutes = s.plannedMin if s.plannedMin is not None else int(swift_round(sum(g.minutes * 60 for g in segs) / 60))
        return Train(date, title, s.type.value, minutes, None, rows, link, done)
    rows = []
    for w in ws:
        if len(rows) == 3:
            break
        if w.supersetExerciseId and (sup := h.superset(w.supersetExerciseId)) is not None:
            rows.append(Exercise(sup.name, f"{sup.rounds} 轮 · {len(sup.exerciseIds)} 个动作"))
            continue
        x = h.exercise(w.exerciseId) if w.exerciseId else None
        if x is None:
            continue
        c = h.category(x.categoryId)
        rows.append(Exercise(c.name if c else x.name, sets_text(x.setting, f)))
    est = int(swift_round(sum(estimated_seconds(w, h) for w in ws) / 60))
    minutes = s.plannedMin if s.plannedMin is not None else (est if est > 0 else None)
    return Train(date, title, s.type.value, minutes, muscles[:3], rows, link, done)


def diet_part(h: HealthState, date: str) -> Diet:
    """Logged meals only; the target is the day's setting, else the total target."""
    meals = [m for m in diet.meals_on(date, h) if m.logged is not None and m.skipped is not True]
    eaten, t = diet.logged_total(date, h), diet.target(date, h)
    tm = t.macro if t else None

    def r(v: float) -> float:
        return swift_round(v * 10) / 10
    logged = [mt.id for mt in h.meal_type_list if any(m.mealSession == mt.id for m in meals)]
    return Diet(logged, [meal_types.short(x, h) for x in logged], r(eaten.kcal), tm.kcal if tm else None,
                [r(eaten.protein), tm.protein if tm else None], [r(eaten.carb), tm.carb if tm else None],
                [r(eaten.fat), tm.fat if tm else None], DIET_LINK)


def health(h: HealthState, today: str, f: TrainFormat) -> HealthPart:
    nxt = dates.adding(1, today)
    t = diet.target(nxt, h)
    tm = t.macro if t else None
    return HealthPart(train(h, today, f), diet_part(h, today),
                      Tomorrow(nxt, train(h, nxt, f), tm.kcal if tm else None, tm.protein if tm else None,
                               tm.carb if tm else None, tm.fat if tm else None))
