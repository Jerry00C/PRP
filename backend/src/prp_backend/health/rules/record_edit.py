"""过去的记录可以改 (RecordEdit.swift): Mine → 训练历史 → 「编辑记录」. Any done session up to 6 weeks back: its length
and feel; strength sets; timed sets; a run's time, distance and both logs. Yoga uses YogaRules.record."""
from __future__ import annotations

from dataclasses import dataclass, field

from prp_backend.health.model import (ActualSet, ActualTimedSet, CategoryType, Feel, HeartEntry, RunRecord, RunSetting,
                                      SessionStatus, SetsRepsRecord, SetsRepsSetting, SpeedEntry, TimedRecord, TimedSetting,
                                      TrainingSession, WeightUnit, WorkoutStatus)
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import RuleError, plain, prefix, swift_int, swift_round, trim, trim_nl
from prp_backend.health.rules.fmt import POUNDS_PER_KG, TrainFormat, timer
from prp_backend.health.rules.library import exercise_ids
from prp_backend.health.rules.run import number, parse_bpm, parse_clock, parse_distance, parse_incline, parse_speed
from prp_backend.health.state import HealthChanges, HealthState

MAX_KG = 500.0
TYPE_EN = {CategoryType.weight: "Weight", CategoryType.yoga: "Yoga", CategoryType.run: "Run"}


@dataclass
class SetRow:
    id: str
    kg: str = ""
    reps: str = ""
    rir: str = ""
    seconds: str = ""          # timed sets
    restSec: float = 0         # kept as recorded


@dataclass
class LogRow:
    id: str
    time: str = ""             # 「05:02」
    speed: str = ""            # in the display unit
    incline: str = ""
    bpm: str = ""


@dataclass
class Part:
    exerciseId: str
    label: str                 # 「Lat Pulldown」 / 「A1 Cable Chest Fly」
    kind: str                  # sets | timed | run
    rows: list[SetRow] = field(default_factory=list)
    duration: str = ""
    distance: str = ""
    speedLog: list[LogRow] = field(default_factory=list)
    heartLog: list[LogRow] = field(default_factory=list)


@dataclass
class Item:
    workoutId: str
    name: str
    parts: list[Part]
    isSuperset: bool
    skipReason: str = ""


@dataclass
class RecordDraft:
    sessionId: str
    type: CategoryType
    title: str
    minutes: str               # a run's length is its timer
    feel: Feel | None
    items: list[Item]
    nextRow: int = 0
    originalMinutes: str = ""

    def new_row_id(self) -> str:
        self.nextRow += 1
        return f"new{self.nextRow}"


def _n(v: float) -> str:
    return plain(swift_round(v * 100) / 100)


def can_edit(s: TrainingSession, today: str) -> bool:
    """Done, and within the history range (today − 6 weeks … today)."""
    return s.status == SessionStatus.done and dates.adding(-41, today) <= s.date <= today


def draft(session_id: str, state: HealthState, fmt: TrainFormat) -> RecordDraft | None:
    s = state.session(session_id)
    if s is None or s.type == CategoryType.yoga:
        return None
    items = []
    for w in sorted((w for w in state.workouts if w.sessionId == session_id), key=lambda w: w.order):
        ss = w.supersetExerciseId is not None
        parts = []
        for k, id in enumerate(exercise_ids(w, state)):
            x = state.exercise(id)
            cat = state.category(x.categoryId) if x else None
            name = cat.name if cat else id
            kind = "timed" if x and isinstance(x.setting, TimedSetting) else "run" if x and isinstance(x.setting, RunSetting) else "sets"
            p = Part(id, f"A{k + 1} {name}" if ss else name, kind)
            a = next((r for r in w.actual or [] if r.exerciseId == id), None)
            if isinstance(a, SetsRepsRecord):
                p.rows = [SetRow(f"s{x.setIndex}", kg=_n(fmt.display_weight(x.weightKg)), reps=str(x.reps),
                                 rir=str(x.rir) if x.rir is not None else "", restSec=x.restSec) for x in a.sets]
            elif isinstance(a, TimedRecord):
                p.rows = [SetRow(f"s{x.setIndex}", seconds=_n(x.seconds)) for x in a.sets]
            elif isinstance(a, RunRecord):
                p.duration = timer(a.durationSec)
                p.distance = _n(a.distanceKm) if a.distanceKm is not None else ""
                p.speedLog = [LogRow(f"v{i}", time=timer(e.atSec), speed=fmt.speed(e.speedKmh),
                                     incline=_n(e.inclinePct) if e.inclinePct is not None else "") for i, e in enumerate(a.speedLog)]
                p.heartLog = [LogRow(f"h{i}", time=timer(e.atSec), bpm=str(e.bpm)) for i, e in enumerate(a.heartLog)]
            parts.append(p)
        sup = state.superset(w.supersetExerciseId) if ss else None
        x = state.exercise(w.exerciseId) if w.exerciseId else None
        cat = state.category(x.categoryId) if x else None
        items.append(Item(w.id, sup.name if sup else cat.name if cat else "未知动作", parts, ss, w.skipReason or ""))
    minutes = _n(swift_round((s.activeSec or 0) / 60))
    return RecordDraft(s.id, s.type, f"{s.title or TYPE_EN[s.type]} · {dates.short(s.date)}", minutes, s.feel, items,
                       originalMinutes=minutes)


def add_set(d: RecordDraft, item: int, part: int, state: HealthState, fmt: TrainFormat) -> None:
    """「＋ 加一组」: a row prefilled from the last one (or the variant's target); changes `d`."""
    if not (0 <= item < len(d.items) and 0 <= part < len(d.items[item].parts)):
        return
    id = d.new_row_id()
    p = d.items[item].parts[part]
    if p.rows:
        last = p.rows[-1]
        p.rows.append(SetRow(id, last.kg, last.reps, last.rir, last.seconds, 0))
        return
    x = state.exercise(p.exerciseId)
    s = x.setting if x else None
    if isinstance(s, SetsRepsSetting):
        p.rows.append(SetRow(id, kg=_n(fmt.display_weight(s.weightKg)) if s.weightKg > 0 else ("0" if s.bodyweight else ""),
                             reps=str(s.repsMax if s.repsMax is not None else s.reps), rir=str(s.rir) if s.rir is not None else ""))
    elif isinstance(s, TimedSetting):
        p.rows.append(SetRow(id, seconds=_n((s.sets[0].seconds if s.sets else 30) * (2 if s.perSide else 1))))


def save(d: RecordDraft, state: HealthState, today: str, fmt: TrainFormat) -> HealthChanges:
    """The session's length and feel, each workout's actual records. A workout with no set left becomes skipped
    (with its reason); a skipped one given a set becomes done."""
    s = state.session(d.sessionId)
    if s is None or s.type == CategoryType.yoga:
        raise RuleError("找不到这次训练")
    if not can_edit(s, today):
        raise RuleError("只能改近 6 周已完成的训练")
    c = HealthChanges()
    run_sec = None
    for item in d.items:
        w = next((w for w in state.workouts if w.id == item.workoutId), None)
        if w is None:
            continue
        actual = []
        for p in item.parts:
            at = p.label if item.isSuperset else item.name
            if p.kind == "sets":
                sets = []
                for j, r in enumerate(p.rows):
                    shown = number(r.kg)
                    if shown is None or not shown >= 0:
                        raise RuleError(f"{at} 第 {j + 1} 组：请填写重量")
                    kg = shown / POUNDS_PER_KG if fmt.weightUnit == WeightUnit.lb else shown
                    if not kg <= MAX_KG + 0.001:
                        raise RuleError(f"{at} 第 {j + 1} 组：重量需为 0–500 kg")
                    reps = swift_int(trim(r.reps))
                    if reps is None or not 1 <= reps <= 100:
                        raise RuleError(f"{at} 第 {j + 1} 组：次数需为 1–100")
                    rir = None
                    if trim(r.rir):
                        rir = swift_int(trim(r.rir))
                        if rir is None or not 0 <= rir <= 10:
                            raise RuleError(f"{at} 第 {j + 1} 组：RIR 需为 0–10")
                    sets.append(ActualSet(setIndex=j, weightKg=swift_round(kg * 100) / 100, reps=reps, rir=rir, restSec=r.restSec))
                if sets:
                    actual.append(SetsRepsRecord(exerciseId=p.exerciseId, sets=sets))
            elif p.kind == "timed":
                sets = []
                for j, r in enumerate(p.rows):
                    v = number(r.seconds)
                    if v is None or not 1 <= v <= 3600:
                        raise RuleError(f"{at} 第 {j + 1} 组：时长需为 1–3600 秒")
                    sets.append(ActualTimedSet(setIndex=j, seconds=swift_round(v)))
                if sets:
                    actual.append(TimedRecord(exerciseId=p.exerciseId, sets=sets))
            else:
                if not trim(p.duration) and not trim(p.distance) and not p.speedLog and not p.heartLog:
                    continue                                   # stays skipped
                sec = parse_clock(p.duration).value
                if sec is None or sec < 1:
                    raise RuleError("请填写时长（mm:ss）")
                dist = parse_distance(p.distance)
                if dist.kind == "invalid":
                    raise RuleError("距离需为 0–100 km")
                def time(r: LogRow) -> float | None:
                    t = parse_clock(r.time).value
                    return t if t is not None and t <= sec else None
                speeds = []
                for r in p.speedLog:
                    t = time(r)
                    if t is None:
                        raise RuleError(f"速度记录的时间需为 mm:ss，且不超过时长：{r.time}")
                    v = parse_speed(r.speed, fmt.runUnit).value
                    if v is None:
                        raise RuleError(f"速度需为 1–25 km/h：{r.time}")
                    inc = parse_incline(r.incline)
                    if inc.kind == "invalid":
                        raise RuleError(f"坡度需为 0–15%：{r.time}")
                    speeds.append(SpeedEntry(atSec=t, speedKmh=v, inclinePct=inc.value))
                hearts = []
                for r in p.heartLog:
                    t = time(r)
                    if t is None:
                        raise RuleError(f"心率记录的时间需为 mm:ss，且不超过时长：{r.time}")
                    v = parse_bpm(r.bpm).value
                    if v is None:
                        raise RuleError(f"心率需为 30–250：{r.time}")
                    hearts.append(HeartEntry(atSec=t, bpm=int(v)))
                actual.append(RunRecord(exerciseId=p.exerciseId, durationSec=sec, distanceKm=dist.value,
                                        speedLog=sorted(speeds, key=lambda e: e.atSec), heartLog=sorted(hearts, key=lambda e: e.atSec)))
                run_sec = sec
        if not actual:
            why = trim_nl(item.skipReason)
            w = w.model_copy(deep=True, update={"status": WorkoutStatus.skipped, "actual": None, "skipReason": prefix(why, 200) or None})
        else:
            w = w.model_copy(deep=True, update={"status": WorkoutStatus.done, "actual": actual, "skipReason": None})
        c.workouts.append(w)
    upd = {"feel": d.feel}
    if run_sec is not None:
        upd["activeSec"] = run_sec
    elif d.minutes != d.originalMinutes:
        m = number(d.minutes)
        if m is None or not 0 <= m <= 600:
            raise RuleError("时长需为 0–600 分钟")
        upd["activeSec"] = swift_round(m * 60)
    c.sessions = [s.model_copy(deep=True, update=upd)]
    return c
