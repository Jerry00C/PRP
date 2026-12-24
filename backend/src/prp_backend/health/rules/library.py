"""Mine → 动作库 (MineLibrary.swift): categories, variants, supersets."""
from __future__ import annotations

import re
from dataclasses import dataclass

from prp_backend.health.model import (CategoryType, Exercise, ExerciseCategory, RunDisplayUnit, RunRecord, RunSegment,
                                      RunSetting, SetsRepsRecord, SetsRepsSetting, SupersetExercise, TimedRecord, TimedSet,
                                      TimedSetting, UrlVideo, WorkoutStatus, YouTubeVideo, is_http_url, youtube_video_id)
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import RuleError, count, prefix, swift_double, swift_int, trim
from prp_backend.health.rules.fmt import TrainFormat, n
from prp_backend.health.rules.run import parse_incline, parse_speed
from prp_backend.health.state import HealthChanges, HealthState

TYPE_CN = {CategoryType.weight: "力量", CategoryType.yoga: "瑜伽", CategoryType.run: "跑步"}


# MARK: forms

@dataclass
class SetsRepsForm:
    sets: int | None = 3
    reps: int | None = 10
    repsMax: int | None = None
    weightKg: float | None = None
    rir: int | None = 3
    rirMin: int | None = None
    restSec: float | None = 90
    perSide: bool = False
    bodyweight: bool = False
    prTest: bool = False


@dataclass
class TimedForm:
    durations: str            # 「45, 30」 seconds
    restSec: float | None = None


@dataclass
class RunLinesForm:
    lines: str                # one segment per line: 名称 分钟 [速度 [km/h|mph]] [坡度%]


VariantForm = SetsRepsForm | TimedForm | RunLinesForm


@dataclass
class CategoryDraft:
    id: str | None
    name: str
    type: CategoryType
    muscles: str
    cue: str
    prKg: float | None
    videoURL: str
    removeVideo: bool = False


@dataclass
class LibraryRow:
    id: str
    name: str
    type: CategoryType
    subtitle: str
    pr: str | None
    hasVideo: bool


# MARK: lookups

def exercise_ids(w, state: HealthState) -> list[str]:
    """TrainRules.exerciseIds: the workout's variant, or the variants of its superset."""
    if w.exerciseId is not None:
        return [w.exerciseId]
    ss = state.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
    return list(ss.exerciseIds) if ss else []


def type_of(exercise_id: str, state: HealthState) -> CategoryType | None:
    x = state.exercise(exercise_id)
    c = state.category(x.categoryId) if x else None
    return c.type if c else None


def name_of(exercise_id: str, state: HealthState) -> str:
    """The category name (the variant's own name is not shown in pickers)."""
    x = state.exercise(exercise_id)
    c = state.category(x.categoryId) if x else None
    return c.name if c else exercise_id


def _matches(text: str, query: str) -> bool:
    q = trim(query).lower()
    return not q or q in text.lower()


def library_rows(state: HealthState, type: CategoryType | None, query: str, format: TrainFormat) -> list[LibraryRow]:
    out = []
    for c in state.categories:
        if (type is not None and c.type != type) or not _matches(c.name + " " + " ".join(c.targetMuscle), query):
            continue
        k = sum(1 for x in state.exercises if x.categoryId == c.id)
        sub = TYPE_CN[c.type] + ("" if not c.targetMuscle else " · " + " · ".join(c.targetMuscle)) + f" · {k} 个变体"
        out.append(LibraryRow(id=c.id, name=c.name, type=c.type, subtitle=sub,
                              pr=format.weight(c.prKg) if c.prKg is not None else None, hasVideo=c.video is not None))
    return out


def variant_in_use(id: str, state: HealthState) -> bool:
    return any(id in exercise_ids(w, state) for w in state.workouts) or any(id in s.exerciseIds for s in state.supersets)


def category_in_use(id: str, state: HealthState) -> bool:
    """The category has planned or recorded training."""
    vs = {x.id for x in state.exercises if x.categoryId == id}
    return any(vs & set(exercise_ids(w, state)) for w in state.workouts)


# MARK: categories

def _video_url(v) -> str:
    return v.url if isinstance(v, (YouTubeVideo, UrlVideo)) else ""


def save_category(d: CategoryDraft, state: HealthState, new_id: str) -> HealthChanges:
    name = trim(d.name)
    if not name or count(name) > 40:
        raise RuleError("请输入名称")
    if d.type == CategoryType.yoga:
        raise RuleError("瑜伽不用动作库，视频写在瑜伽训练里")
    old = state.category(d.id) if d.id is not None else None
    if old and old.type != d.type and category_in_use(old.id, state):
        raise RuleError("这个动作已有训练安排或记录，不能改类型")
    video = old.video if old else None
    url = trim(d.videoURL)
    old_url = _video_url(old.video) if old else ""
    if d.removeVideo or (not url and old_url):
        video = None
    elif url and url != old_url:
        vid = youtube_video_id(url)
        if vid is not None:
            video = YouTubeVideo(videoId=vid, url=url)
        elif is_http_url(url):
            video = UrlVideo(url=url)
        else:
            raise RuleError("请输入 http(s) 视频链接")
    muscles = [trim(m) for m in re.split(r"[,，、·]", d.muscles)]
    muscles = [m for m in muscles if m][:10]
    cue = trim(d.cue)
    run = d.type == CategoryType.run          # a run has no muscles / PR
    pr = d.prKg if d.prKg is not None and 0 < d.prKg <= 2000 else None
    c = HealthChanges()
    c.categories = [ExerciseCategory(id=old.id if old else new_id, name=name, type=d.type,
                                     targetMuscle=[] if run else muscles, cue=prefix(cue, 100) if cue else None,
                                     video=video, prKg=None if run else pr)]
    return c


def delete_category(id: str, state: HealthState) -> HealthChanges:
    """With its variants, and supersets that would lose a variant."""
    if category_in_use(id, state):
        raise RuleError("这个动作已有训练安排或记录，不能删除")
    vs = {x.id for x in state.exercises if x.categoryId == id}
    c = HealthChanges()
    c.deleteCategoryIds = {id}
    c.deleteExerciseIds = vs
    c.deleteSupersetIds = {s.id for s in state.supersets if vs & set(s.exerciseIds)}
    return c


# MARK: variants

_RUN_LINE = re.compile(r"^(.+?)\s+([\d.]+)(?:\s+([\d.]+)\s*(km/h|mph)?)?(?:\s+([\d.]+)\s*%)?$")


def setting(form: VariantForm):
    """The variant form's fields → a setting (same checks as when adding a variant)."""
    if isinstance(form, SetsRepsForm):
        f = form
        if not (f.sets is not None and 1 <= f.sets <= 20 and f.reps is not None and 1 <= f.reps <= 100):
            raise RuleError("组数 1–20、次数 1–100")
        w = f.weightKg if f.weightKg is not None else 0
        if not 0 <= w <= 2000:
            raise RuleError("重量需为 0–2000")
        if f.rir is not None and not 0 <= f.rir <= 10:
            raise RuleError("RIR 需为 0–10")
        if f.repsMax is not None and not (f.repsMax > f.reps and f.repsMax <= 200):
            raise RuleError("次数上限需大于次数")
        if f.rirMin is not None and not (f.rir is not None and 0 <= f.rirMin < f.rir):
            raise RuleError("RIR 下限需小于上限")
        return SetsRepsSetting(sets=f.sets, reps=f.reps, repsMax=f.repsMax, perSide=True if f.perSide else None, weightKg=w,
                               bodyweight=True if f.bodyweight else None, rir=f.rir, rirMin=f.rirMin,
                               restSec=f.restSec if f.restSec is not None else 90, isPrTest=True if f.prTest else None)
    if isinstance(form, TimedForm):
        parts = [p for p in re.split(r"[,， \n]", form.durations) if p]
        d = [swift_double(p) for p in parts]
        if not parts or None in d or len(d) > 20 or not all(1 <= x <= 3600 for x in d):
            raise RuleError("请填写每组时长（秒）")
        return TimedSetting(sets=[TimedSet(seconds=x) for x in d], restSec=form.restSec if form.restSec is not None else 0)
    segs = []
    for line in (trim(x) for x in form.lines.split("\n")):
        if not line:
            continue
        m = _RUN_LINE.match(line)
        if not m:
            raise RuleError("格式：名称 分钟 [速度] [坡度%]")
        minutes = swift_double(m.group(2))
        if minutes is None or not 0 < minutes <= 300:
            raise RuleError(f"分钟需为 0.1–300：{line}")
        speed = None
        if m.group(3) is not None:
            unit = RunDisplayUnit(m.group(4)) if m.group(4) else RunDisplayUnit.kmh
            speed = parse_speed(m.group(3), unit).value
            if speed is None:
                raise RuleError(f"速度需为 1–25 km/h：{line}")
        incl = None
        if m.group(5) is not None:
            incl = parse_incline(m.group(5)).value
            if incl is None:
                raise RuleError(f"坡度需为 0–15%：{line}")
        segs.append(RunSegment(name=m.group(1), minutes=minutes, speedKmh=speed, inclinePct=incl))
    if not segs:
        raise RuleError("至少一段")
    return RunSetting(segments=segs)


def add_variant(category_id: str, name: str, form: VariantForm, state: HealthState, new_id: str) -> HealthChanges:
    name = trim(name)
    if not name or count(name) > 40:
        raise RuleError("请输入变体名称")
    cat = state.category(category_id)
    if cat is None:
        raise RuleError("找不到动作")
    if isinstance(form, RunLinesForm):
        if cat.type != CategoryType.run:
            raise RuleError("力量动作不能加跑步分段")
    elif cat.type == CategoryType.run:
        raise RuleError("跑步动作只能加跑步分段")
    c = HealthChanges()
    c.exercises = [Exercise(id=new_id, categoryId=category_id, name=name, setting=setting(form))]
    return c


def delete_variant(id: str, state: HealthState) -> HealthChanges:
    if variant_in_use(id, state):
        raise RuleError("该变体已在训练或超级组中使用，不能删除")
    c = HealthChanges()
    c.deleteExerciseIds = {id}
    return c


def variant_history(exercise_id: str, state: HealthState, format: TrainFormat) -> list[str]:
    """The last three actual records, e.g. 「11/25 40×5 42.5×5」."""
    def date(w) -> str:
        s = state.session(w.sessionId)
        return s.date if s else ""
    ws = [w for w in state.workouts if w.status == WorkoutStatus.done and any(r.exerciseId == exercise_id for r in w.actual or [])]
    out = []
    for w in sorted(ws, key=date, reverse=True)[:3]:
        r = next(r for r in w.actual if r.exerciseId == exercise_id)
        if isinstance(r, SetsRepsRecord):
            body = " ".join(f"{n(format.display_weight(s.weightKg))}×{s.reps}" for s in r.sets)
        elif isinstance(r, TimedRecord):
            body = " ".join(f"{n(s.seconds)}s" for s in r.sets)
        else:
            assert isinstance(r, RunRecord)
            body = format.run_summary(r)
        out.append(f"{dates.short(date(w))} {body}")
    return out


# MARK: supersets

def rest_range(text: str) -> tuple[float | None, float] | None:
    """「90」 → (None, 90); 「75–90」 → (75, 90); seconds 0–600."""
    t = trim(text).replace("—", "–").replace("~", "–").replace("-", "–")
    parts = [trim(p) for p in t.split("–") if p]
    v = [swift_double(p) for p in parts]
    if not parts or len(parts) > 2 or None in v or not all(0 <= x <= 600 for x in v):
        return None
    if len(v) == 1:
        return (None, v[0])
    if v[0] > v[1]:
        return None
    return (None, v[1]) if v[0] == v[1] else (v[0], v[1])


def add_superset(name: str, exercise_ids_: list[str], rounds: str, rest: str, state: HealthState, new_id: str) -> HealthChanges:
    """动作库「＋ 超级组」: 2–6 variants of one type, rounds 1–20, rest 「90」 or 「75–90」."""
    name = trim(name)
    if not name or count(name) > 40:
        raise RuleError("请输入名称")
    if not 2 <= len(exercise_ids_) <= 6:
        raise RuleError("超级组需要 2–6 个变体")
    if len(set(exercise_ids_)) != len(exercise_ids_):
        raise RuleError("同一个变体只能放一次")
    types = [type_of(i, state) for i in exercise_ids_]
    if None in types:
        raise RuleError("找不到变体")
    if len(set(types)) != 1:
        raise RuleError("超级组里的变体要是同一类型")
    k = swift_int(trim(rounds))
    if k is None or not 1 <= k <= 20:
        raise RuleError("轮数 1–20")
    r = rest_range(rest)
    if r is None:
        raise RuleError("每轮休息格式：90 或 75–90（秒）")
    c = HealthChanges()
    c.supersets = [SupersetExercise(id=new_id, name=name, exerciseIds=list(exercise_ids_), rounds=k,
                                    restBetweenRoundsSec=r[1], restBetweenRoundsSecMin=r[0])]
    return c




# MARK: 动作库 · 超级组 (SupersetLibrary.swift). In a superset the rounds are the sets.

@dataclass
class SupersetRow:
    id: str
    name: str
    detail: str                # 「2 个动作 · 3 轮 · 每轮休息 1:15–1:30」
    uses: int                  # workouts (planned or done) that use it


@dataclass
class SupersetMember:
    id: str
    tag: str                   # A1, A2 …
    name: str
    variant: str
    detail: str                # 「每轮 8–12 · 30 kg · RIR 2」


@dataclass
class SupersetDraft:
    id: str
    name: str
    exerciseIds: list[str]
    rounds: str
    rest: str


def _rest_text(ss: SupersetExercise) -> str:
    from prp_backend.health.rules.fmt import rest
    mx = ss.restBetweenRoundsSec or 0
    return f"{rest(ss.restBetweenRoundsSecMin)}–{rest(mx)}" if ss.restBetweenRoundsSecMin is not None else rest(mx)


def _uses(id: str, state: HealthState) -> list:
    return [w for w in state.workouts if w.supersetExerciseId == id]


def superset_rows(state: HealthState, query: str, format: TrainFormat) -> list[SupersetRow]:
    """By name (case ignored, like the App's localized order for these names)."""
    q = trim(query).lower()
    sss = sorted((s for s in state.supersets if not q or q in s.name.lower()), key=lambda s: (s.name.casefold(), s.name))
    return [SupersetRow(s.id, s.name, f"{len(s.exerciseIds)} 个动作 · {s.rounds} 轮 · 每轮休息 {_rest_text(s)}", len(_uses(s.id, state)))
            for s in sss]


def superset_draft(id: str, state: HealthState) -> SupersetDraft | None:
    ss = state.superset(id)
    if ss is None:
        return None
    mx = ss.restBetweenRoundsSec or 0
    rest = f"{int(ss.restBetweenRoundsSecMin)}–{int(mx)}" if ss.restBetweenRoundsSecMin is not None else str(int(mx))
    return SupersetDraft(ss.id, ss.name, list(ss.exerciseIds), str(ss.rounds), rest)


def superset_members(ids: list[str], state: HealthState, format: TrainFormat) -> list[SupersetMember]:
    out = []
    for i, id in enumerate(ids):
        x = state.exercise(id)
        detail = format.setting(x.setting, superset_rounds=1) if x else "已删除"
        if detail.startswith("1 × "):
            detail = "每轮 " + detail[4:]
        cat = state.category(x.categoryId) if x else None
        out.append(SupersetMember(id, f"A{i + 1}", cat.name if cat else "?", x.name if x else "", detail))
    return out


def save_superset(d: SupersetDraft, state: HealthState) -> HealthChanges:
    """Name, rounds and rest can always change; the exercises only while no training has a record with it."""
    ss = state.superset(d.id)
    if ss is None:
        raise RuleError("找不到超级组")
    if d.exerciseIds != ss.exerciseIds and any(w.status != WorkoutStatus.planned for w in _uses(ss.id, state)):
        raise RuleError("已有记录，不能换动作（要换请新建超级组）")
    n = add_superset(d.name, d.exerciseIds, d.rounds, d.rest, state, ss.id).supersets[0]
    c = HealthChanges()
    c.supersets = [ss.model_copy(deep=True, update={"name": n.name, "exerciseIds": n.exerciseIds, "rounds": n.rounds,
                                                    "restBetweenRoundsSec": n.restBetweenRoundsSec,
                                                    "restBetweenRoundsSecMin": n.restBetweenRoundsSecMin})]
    return c


def delete_superset(id: str, state: HealthState) -> HealthChanges:
    """Only a superset no training uses."""
    if state.superset(id) is None:
        raise RuleError("找不到超级组")
    n = len(_uses(id, state))
    if n > 0:
        raise RuleError(f"有 {n} 次训练用了它，先从训练里移除")
    c = HealthChanges()
    c.deleteSupersetIds = {id}
    return c
