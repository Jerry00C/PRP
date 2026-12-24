"""训练计划：新建 / 编辑 / 删除, and 「调整」 of a planned item (PlanEdit.swift). Only sessions that have not started
(planned) can be changed; every workout of a session has the session's type."""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Callable

from prp_backend.health.model import (CategoryType, Exercise, RunSetting, SessionStatus, SetsRepsSetting, TimedSetting,
                                      TrainingSession, Workout)
from prp_backend.health.rules import dates, library, yoga
from prp_backend.health.rules.common import RuleError, count, plain, swift_double, swift_int, trim
from prp_backend.health.rules.fmt import TrainFormat
from prp_backend.health.rules.library import SetsRepsForm, TimedForm, name_of, type_of
from prp_backend.health.rules.run import parse_incline, parse_speed
from prp_backend.health.state import HealthChanges, HealthState

NOT_PLANNED = "只能修改还没开始的训练"


@dataclass
class DraftItem:
    id: str                       # the workout id, or a temporary one for a new item
    exerciseId: str | None = None
    supersetId: str | None = None


@dataclass
class SessionDraft:
    """The 「编辑训练」 page as typed."""
    date: str
    type: CategoryType
    id: str | None = None         # None = new session
    title: str = ""
    plannedStart: str = ""        # "" = none, else HH:MM
    plannedMin: str = ""          # "" = none
    items: list[DraftItem] = field(default_factory=list)
    videoURL: str = ""            # yoga: the video instead of items; all empty = no video
    videoTitle: str = ""
    videoMinutes: str = ""

    @property
    def has_video(self) -> bool:
        return any(trim(x) for x in (self.videoURL, self.videoTitle, self.videoMinutes))


@dataclass
class PlanSaveResult:
    changes: HealthChanges
    sessionId: str


@dataclass
class RunRow:
    name: str
    minutes: str
    speed: str                    # in the display unit; "" = 速度待定
    incline: str                  # % ; "" = none


@dataclass
class RunRowsForm:
    rows: list[RunRow]


AdjustForm = SetsRepsForm | TimedForm | RunRowsForm


@dataclass
class PickerVariant:
    id: str
    name: str
    detail: str


@dataclass
class PickerCategory:
    id: str
    name: str
    variants: list[PickerVariant]


@dataclass
class PickerSuperset:
    id: str
    name: str
    detail: str


@dataclass
class PlanPicker:
    categories: list[PickerCategory]
    supersets: list[PickerSuperset]


def can_edit(s: TrainingSession, active_session_id: str | None) -> bool:
    return s.status == SessionStatus.planned and s.id != active_session_id


def _workouts(session_id: str, state: HealthState) -> list[Workout]:
    return sorted((w for w in state.workouts if w.sessionId == session_id), key=lambda w: w.order)


def draft(session_id: str, state: HealthState) -> SessionDraft | None:
    s = state.session(session_id)
    if s is None:
        return None
    return SessionDraft(id=s.id, date=s.date, type=s.type, title=s.title or "", plannedStart=s.plannedStart or "",
                        plannedMin=str(s.plannedMin) if s.plannedMin is not None else "",
                        items=[DraftItem(w.id, w.exerciseId, w.supersetExerciseId) for w in _workouts(session_id, state)],
                        videoURL=s.video.url if s.video else "", videoTitle=s.video.title if s.video else "",
                        videoMinutes=str(s.video.durationMin) if s.video else "")


def time(t: str) -> str | None:
    """「16:30」 / 「7:05」 → 「07:05」; None when not a time."""
    p = [x for x in trim(t).replace("：", ":").split(":") if x]
    if len(p) != 2:
        return None
    h, m = swift_int(p[0]), swift_int(p[1])
    if h is None or m is None or count(p[1]) != 2 or not 0 <= h <= 23 or not 0 <= m <= 59:
        return None
    return f"{h:02d}:{m:02d}"


def save(d: SessionDraft, state: HealthState, today: str, new_id: Callable[[str], str]) -> PlanSaveResult:
    """A new or changed session: 排在当天最后 when new or moved to another day; workouts in the draft's order."""
    old = state.session(d.id) if d.id is not None else None
    if d.id is not None and (old is None or old.status != SessionStatus.planned):
        raise RuleError(NOT_PLANNED)
    if not dates.is_valid(d.date):
        raise RuleError("请选择日期")
    if (old is None or old.date != d.date) and d.date < today:
        raise RuleError("只能安排今天及以后的训练")
    title = trim(d.title)
    if count(title) > 40:
        raise RuleError("标题最多 40 字")
    start = None
    if trim(d.plannedStart):
        start = time(d.plannedStart)
        if start is None:
            raise RuleError("开始时间格式：HH:MM")
    minutes = None
    mt = trim(d.plannedMin)
    if mt:
        minutes = swift_int(mt)
        if minutes is None or not 1 <= minutes <= 600:
            raise RuleError("计划时长需为 1–600 分钟")
    video = None
    if d.type == CategoryType.yoga:
        if d.has_video:
            video = yoga.video(d.videoURL, d.videoTitle, d.videoMinutes)
            minutes = video.durationMin
        if d.items:
            raise RuleError("瑜伽只放一个视频，不放动作")
    if d.type == CategoryType.run and (len(d.items) > 1 or (d.items and d.items[0].exerciseId is None)):
        raise RuleError("跑步训练只能放一个跑步计划")
    for it in d.items:
        if it.exerciseId is not None:
            if state.exercise(it.exerciseId) is None:
                raise RuleError(f"找不到动作：{it.exerciseId}")
            if type_of(it.exerciseId, state) != d.type:
                raise RuleError(f"动作要和训练类型一致：{name_of(it.exerciseId, state)}")
        elif it.supersetId is not None and (ss := state.superset(it.supersetId)) is not None:
            if not all(type_of(x, state) == d.type for x in ss.exerciseIds):
                raise RuleError(f"动作要和训练类型一致：{ss.name}")
        else:
            raise RuleError("找不到动作")

    sid = old.id if old else new_id("session")
    orders = [s.order for s in state.sessions if s.date == d.date and s.id != sid]
    s = old.model_copy(deep=True) if old else TrainingSession(id=sid, date=d.date, order=0, type=d.type)
    if old is None or old.date != d.date:
        s.order = (max(orders) if orders else -1) + 1
    s.date, s.type, s.title, s.plannedStart = d.date, d.type, title or None, start
    if s.plannedMin != minutes:
        s.plannedMinMax = None
    s.plannedMin = minutes
    s.video = video
    s.editedManually = True

    c = HealthChanges()
    c.sessions = [s]
    existing = [w for w in state.workouts if w.sessionId == sid]
    k = 0
    for i, it in enumerate(d.items):
        w = next((w for w in existing if w.id == it.id), None)
        if w is not None:
            c.workouts.append(w.model_copy(deep=True, update={"order": i}))
        else:
            c.workouts.append(Workout(id=new_id(f"workout{k}"), sessionId=sid, order=i, exerciseId=it.exerciseId,
                                      supersetExerciseId=it.supersetId if it.exerciseId is None else None))
            k += 1
    c.deleteWorkoutIds = {w.id for w in existing} - {it.id for it in d.items}
    return PlanSaveResult(changes=c, sessionId=sid)


def delete(session_id: str, state: HealthState) -> HealthChanges:
    """「删除这次训练」."""
    s = state.session(session_id)
    if s is None or s.status != SessionStatus.planned:
        raise RuleError(NOT_PLANNED)
    c = HealthChanges()
    c.deleteSessionIds = {session_id}
    c.deleteWorkoutIds = {w.id for w in state.workouts if w.sessionId == session_id}
    return c


def picker(type: CategoryType, query: str, state: HealthState, format: TrainFormat) -> PlanPicker:
    """「添加动作」: variants of the session's type, by exercise, and supersets."""
    q = trim(query).lower()
    cats = []
    for c in state.categories:
        if c.type != type or (q and q not in (c.name + " " + " ".join(c.targetMuscle)).lower()):
            continue
        vs = [PickerVariant(x.id, x.name, format.setting(x.setting)) for x in state.exercises if x.categoryId == c.id]
        if vs:
            cats.append(PickerCategory(c.id, c.name, vs))
    sss = []
    for s in state.supersets:
        names = [name_of(x, state) for x in s.exerciseIds]
        if not s.exerciseIds or not all(type_of(x, state) == type for x in s.exerciseIds):
            continue
        if q and q not in (s.name + " " + " ".join(names)).lower():
            continue
        sss.append(PickerSuperset(s.id, s.name, f"{s.rounds} 轮 · " + " + ".join(names)))
    return PlanPicker(cats, sss)


# MARK: 调整

def usage(variant_id: str, state: HealthState) -> int:
    """Planned workouts that use this variant (directly or in a superset)."""
    def uses(w: Workout) -> bool:
        s = state.session(w.sessionId)
        if s is None or s.status != SessionStatus.planned:
            return False
        ss = state.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
        return w.exerciseId == variant_id or (ss is not None and variant_id in ss.exerciseIds)
    return sum(1 for w in state.workouts if uses(w))


def form(setting, format: TrainFormat) -> AdjustForm:
    if isinstance(setting, SetsRepsSetting):
        s = setting
        return SetsRepsForm(sets=s.sets, reps=s.reps, repsMax=s.repsMax, weightKg=s.weightKg, rir=s.rir, rirMin=s.rirMin,
                            restSec=s.restSec, perSide=s.perSide is True, bodyweight=s.bodyweight is True, prTest=s.isPrTest is True)
    if isinstance(setting, TimedSetting):
        return TimedForm(durations=", ".join(plain(x.seconds) for x in setting.sets), restSec=setting.restSec)
    return RunRowsForm([RunRow(name=g.name, minutes=plain(g.minutes),
                               speed=format.speed(g.speedKmh) if g.speedKmh is not None else "",
                               incline=plain(g.inclinePct) if g.inclinePct is not None else "") for g in setting.segments])


def setting_from(f: AdjustForm, original, format: TrainFormat):
    """The form → a setting; a run keeps each segment's note and longer end."""
    if isinstance(f, SetsRepsForm):
        return library.setting(f)
    if isinstance(f, TimedForm):
        t = library.setting(f)
        if isinstance(original, TimedSetting):
            shortest = min((x.seconds for x in t.sets), default=0)
            t.perSide = original.perSide
            t.secondsMin = original.secondsMin if original.secondsMin is not None and original.secondsMin <= shortest else None
        return t
    if not isinstance(original, RunSetting) or len(f.rows) != len(original.segments):
        raise RuleError("分段不匹配")
    segs = [g.model_copy(deep=True) for g in original.segments]
    for g, row in zip(segs, f.rows):
        m = swift_double(trim(row.minutes))
        if m is None or not 0.1 <= m <= 300:
            raise RuleError(f"{row.name}：分钟需为 0.1–300")
        g.minutes = m
        if g.minutesMax is not None and g.minutesMax < m:
            g.minutesMax = None
        sp = parse_speed(row.speed, format.runUnit)
        if sp.kind == "invalid":
            raise RuleError(f"{row.name}：速度需为 1–25 km/h")
        g.speedKmh = sp.value
        inc = parse_incline(row.incline)
        if inc.kind == "invalid":
            raise RuleError(f"{row.name}：坡度需为 0–15%")
        g.inclinePct = inc.value
    return RunSetting(segments=segs)


def _planned_workout(id: str, state: HealthState) -> tuple[Workout, TrainingSession]:
    w = next((w for w in state.workouts if w.id == id), None)
    s = state.session(w.sessionId) if w else None
    if w is None or s is None:
        raise RuleError("找不到这一项")
    if s.status != SessionStatus.planned:
        raise RuleError(NOT_PLANNED)
    return w, s


def adjust_only_this(workout_id: str, f: AdjustForm, state: HealthState, format: TrainFormat, new_id: str) -> HealthChanges:
    """「只改这次」: a copy of the variant (name + date) for this workout only; the library variant is untouched."""
    w, s = _planned_workout(workout_id, state)
    x = state.exercise(w.exerciseId) if w.exerciseId is not None else None
    if x is None:
        raise RuleError("找不到动作")
    st = setting_from(f, x.setting, format)
    c = HealthChanges()
    c.exercises = [Exercise(id=new_id, categoryId=x.categoryId, name=f"{x.name} · {dates.short(s.date)}", setting=st)]
    c.workouts = [w.model_copy(deep=True, update={"exerciseId": new_id})]
    c.sessions = [s.model_copy(deep=True, update={"editedManually": True})]
    return c


def adjust_library(variant_id: str, f: AdjustForm, state: HealthState, format: TrainFormat) -> HealthChanges:
    """「改动作库里的变体」: every planned workout using it changes; finished records keep their actual values."""
    x = state.exercise(variant_id)
    if x is None:
        raise RuleError("找不到动作")
    c = HealthChanges()
    c.exercises = [x.model_copy(deep=True, update={"setting": setting_from(f, x.setting, format)})]
    return c


def adjust_superset(workout_id: str, only_this: bool, rounds: str, rest: str, state: HealthState, new_id: str) -> HealthChanges:
    """Superset 「调整」: rounds and the rest between rounds, as 「只改这次」 (a copy) or in the library."""
    w, s = _planned_workout(workout_id, state)
    ss = state.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
    if ss is None:
        raise RuleError("找不到超级组")
    k = swift_int(trim(rounds))
    if k is None or not 1 <= k <= 20:
        raise RuleError("轮数 1–20")
    r = library.rest_range(rest)
    if r is None:
        raise RuleError("每轮休息格式：90 或 75–90（秒）")
    ss = ss.model_copy(deep=True, update={"rounds": k, "restBetweenRoundsSec": r[1], "restBetweenRoundsSecMin": r[0]})
    c = HealthChanges()
    if only_this:
        ss.id, ss.name = new_id, f"{ss.name} · {dates.short(s.date)}"
        c.workouts = [w.model_copy(deep=True, update={"supersetExerciseId": new_id})]
        c.sessions = [s.model_copy(deep=True, update={"editedManually": True})]
    c.supersets = [ss]
    return c


def update_variant(id: str, name: str, f: AdjustForm, state: HealthState, format: TrainFormat) -> HealthChanges:
    """动作库 → 编辑已有变体 (same as 「改动作库里的变体」, plus the name)."""
    name = trim(name)
    if not name or count(name) > 40:
        raise RuleError("请输入变体名称")
    c = adjust_library(id, f, state, format)
    c.exercises[0].name = name
    return c
