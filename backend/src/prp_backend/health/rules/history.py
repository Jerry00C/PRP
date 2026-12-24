"""What the history views compute, ported from HealthDomain: ExerciseHistory (动作页的历史记录), TrainingDetail
(点开一次训练), RunRules.lastRun / runView / lastRunAt (跑步「上一次」) and MineHistory (Mine → 训练 / 饮食历史 and its
date range). Parity with Swift is checked in tests/test_rules_golden_history.py."""
import datetime as _dt
import re
from dataclasses import dataclass, field
from zoneinfo import ZoneInfo

from prp_backend.health.model import (ActualSet, CategoryType, Feel, Meal, RunRecord, SessionStatus, SetsRepsRecord, SpeedEntry,
                                      TimedRecord, TimedSetting, TrainingSession, Workout, WorkoutStatus)
from prp_backend.health.rules import dates
from prp_backend.health.rules.common import swift_round
from prp_backend.health.rules.diet import UNIT_TEXT, logged_total, qty_text, target
from prp_backend.health.rules.fmt import TrainFormat, hold, incline, n, rest, timer
from prp_backend.health.rules.run import average_heart, max_heart
from prp_backend.health.state import HealthState

WEEKDAYS = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
TYPE_CN = {CategoryType.weight: "力量", CategoryType.yoga: "瑜伽", CategoryType.run: "跑步"}
TYPE_EN = {CategoryType.weight: "Weight", CategoryType.yoga: "Yoga", CategoryType.run: "Run"}
FEEL_CN = {Feel.easy: "轻松", Feel.steady: "适中", Feel.hard: "吃力"}


def _weekday(d: str) -> str:
    return WEEKDAYS[dates.weekday(d) - 1]


def _day_month(d: str) -> tuple[str, str]:
    p = [int(x) for x in d.split("-") if x]
    return str(p[2]), f"{p[1]}月"


def _g(v: float) -> str:
    """String(format: "%g", …) of a value rounded to 0.1."""
    return "%g" % (swift_round(v * 10) / 10)


def _number(v: float) -> str:
    r = swift_round(v * 10) / 10
    return str(int(r)) if r == swift_round(r) else "%.1f" % r


def grouped(v: float) -> str:
    """「1,234」."""
    return f"{int(swift_round(v)):,}"


def chip(x: ActualSet, f: TrainFormat) -> str:
    """「45×4」, bodyweight 「×10」."""
    return f"{_number(f.display_weight(x.weightKg))}×{x.reps}" if x.weightKg > 0 else f"×{x.reps}"


def _or(v: str | None, default: str) -> str:
    """Swift `??`: an empty string is kept."""
    return v if v is not None else default


def _skip(w: Workout, default: str) -> str:
    return w.skipReason if w.skipReason else default


def _best_set(sets: list[ActualSet]) -> int | None:
    """Index of the heaviest set (then most reps); the first one on a tie."""
    return max(range(len(sets)), key=lambda i: (sets[i].weightKg, sets[i].reps)) if sets else None


def _longest(sets: list) -> int | None:
    return max(range(len(sets)), key=lambda i: sets[i].seconds) if sets else None


# MARK: 动作页的历史记录

@dataclass
class SetChip:
    text: str  # 「45×4」「×10」「60s」
    best: bool


@dataclass
class HistoryCard:
    id: str  # workout id
    date: str
    day: str  # 「28」
    month: str  # 「11月」
    weekday: str  # 「周六」
    variant: str
    isThisVariant: bool
    feel: Feel | None
    sets: list[SetChip] = field(default_factory=list)
    summary: str = ""  # 「最好 45×4 · 总量 528 kg」, a run's 「30:12 · 5.2 km · ♥ 142」
    skipReason: str | None = None


@dataclass
class HistoryPage:
    cards: list[HistoryCard]
    hasMore: bool


@dataclass
class HistoryFold:
    """The folded line: how many times, 「上次 11/28 · 最好 45 kg × 4」."""
    count: int
    text: str


def _entries(exercise_id: str, excluding: str | None, s: HealthState) -> list[tuple[Workout, TrainingSession, object, str]]:
    """Every done or skipped workout of a done session (not `excluding`) that did one of the exercise's variants, as
    (workout, session, the record for that variant or None when skipped, variant id); newest first."""
    ex = s.exercise(exercise_id)
    if ex is None:
        return []
    variants = {e.id for e in s.exercises if e.categoryId == ex.categoryId}
    out = []
    for w in s.workouts:
        if w.sessionId == excluding or w.status not in (WorkoutStatus.done, WorkoutStatus.skipped):
            continue
        se = s.session(w.sessionId)
        if se is None or se.status != SessionStatus.done:
            continue
        rec = next((a for a in w.actual or [] if a.exerciseId in variants), None)
        if rec is not None:
            out.append((w, se, rec, rec.exerciseId))
        elif w.status == WorkoutStatus.skipped and w.exerciseId is not None and w.exerciseId in variants:
            out.append((w, se, None, w.exerciseId))
    return sorted(out, key=lambda e: (e[1].date, e[1].finishedAt or "", e[0].id), reverse=True)


def exercise_page(exercise_id: str, excluding_session: str | None, limit: int, s: HealthState, f: TrainFormat) -> HistoryPage:
    """The past trainings of this exercise — this variant and its other variants together, newest first."""
    all_ = _entries(exercise_id, excluding_session, s)
    cards = []
    for w, se, rec, vid in all_[:limit]:
        day, month = _day_month(se.date)
        x = s.exercise(vid)
        c = HistoryCard(w.id, se.date, day, month, _weekday(se.date), x.name if x else "", vid == exercise_id, se.feel)
        if rec is None:
            c.skipReason = _skip(w, "跳过")
        elif isinstance(rec, SetsRepsRecord):
            sets = rec.sets
            best = _best_set(sets)
            c.sets = [SetChip(chip(x_, f), i == best) for i, x_ in enumerate(sets)]
            volume = sum(f.display_weight(x_.weightKg) * x_.reps for x_ in sets)
            c.summary = (("最好 " + chip(sets[best], f)) if best is not None else "") + \
                (f" · 总量 {grouped(volume)} {f.weightUnit.value}" if volume > 0 else "")
        elif isinstance(rec, TimedRecord):
            best = _longest(rec.sets)
            c.sets = [SetChip(f"{int(x_.seconds)}s", i == best) for i, x_ in enumerate(rec.sets)]
            c.summary = f"最长 {int(rec.sets[best].seconds)}s" if best is not None else ""
        elif isinstance(rec, RunRecord):
            c.summary = f.run_summary(rec)
        cards.append(c)
    return HistoryPage(cards, len(all_) > limit)


def exercise_fold(exercise_id: str, excluding_session: str | None, s: HealthState, f: TrainFormat) -> HistoryFold | None:
    all_ = _entries(exercise_id, excluding_session, s)
    if not all_:
        return None
    text = f"上次 {dates.short(all_[0][1].date)}"
    sets = [x for e in all_ if isinstance(e[2], SetsRepsRecord) for x in e[2].sets]
    b = _best_set(sets)
    if b is not None and sets[b].weightKg > 0:
        text += f" · 最好 {f.weight(sets[b].weightKg)} × {sets[b].reps}"
    return HistoryFold(len(all_), text)


# MARK: 跑步「上一次」

@dataclass
class RunSeg:
    """One block of 「上一次」: a time range, its value and how high it is among the others (0…1)."""
    fromSec: float
    toSec: float
    label: str  # 「11.5」「142」
    sub: str  # 「2%」 (speed only)
    level: float


@dataclass
class LastRunView:
    title: str  # 「30 min · Z2 · 11/23 周一」
    feel: Feel | None
    duration: str
    distance: str  # 「4.3」, 「—」
    avgSpeed: str  # 「8.5」, 「—」
    avgHeart: str  # 「134」, 「—」
    durationSec: float
    speed: list[RunSeg]
    heart: list[RunSeg]
    speedUnit: str


def run_record(w: Workout) -> RunRecord | None:
    return next((a for a in w.actual or [] if isinstance(a, RunRecord)), None)


def session_run_record(session_id: str, s: HealthState) -> RunRecord | None:
    """The run record of a session (one run workout per run session)."""
    return next((r for w in s.workouts if w.sessionId == session_id for r in [run_record(w)] if r is not None), None)


def run_view(r: RunRecord, se: TrainingSession, name: str, f: TrainFormat) -> LastRunView:
    """A run record as 「上一次」 shows it (also the run card of a training's detail)."""
    def ranges(at: list[float], frm: list[float | None], to: list[float | None]) -> list[tuple[float, float]]:
        return [(frm[i] if frm[i] is not None else at[i],
                 to[i] if to[i] is not None else (at[i + 1] if i + 1 < len(at) else r.durationSec)) for i in range(len(at))]

    def level(v: float, all_: list[float]) -> float:
        if not all_ or max(all_) <= min(all_):
            return 1
        return (v - min(all_)) / (max(all_) - min(all_))
    sr = ranges([e.atSec for e in r.speedLog], [e.fromSec for e in r.speedLog], [e.toSec for e in r.speedLog])
    speeds = [e.speedKmh for e in r.speedLog]
    speed = [RunSeg(sr[i][0], sr[i][1], f.speed(speeds[i]), incline(e.inclinePct) if e.inclinePct is not None else "",
                    level(speeds[i], speeds)) for i, e in enumerate(r.speedLog)]
    hr = ranges([e.atSec for e in r.heartLog], [e.fromSec for e in r.heartLog], [e.toSec for e in r.heartLog])
    bpms = [float(e.bpm) for e in r.heartLog]
    heart = [RunSeg(hr[i][0], hr[i][1], str(e.bpm), "", level(bpms[i], bpms)) for i, e in enumerate(r.heartLog)]
    avg = f.speed(r.distanceKm / (r.durationSec / 3600)) if r.distanceKm is not None and r.durationSec > 0 else "—"
    ah = average_heart(r.heartLog)
    return LastRunView(f"{name} · {dates.short(se.date)} {_weekday(se.date)}", se.feel, timer(r.durationSec),
                       _g(r.distanceKm) if r.distanceKm is not None else "—", avg, str(ah) if ah is not None else "—",
                       r.durationSec, speed, heart, f.speed_label)


def last_run(exercise_id: str, excluding_session: str | None, s: HealthState, f: TrainFormat) -> LastRunView | None:
    """「上一次」: the newest done run of this plan (variant), not `excluding_session`."""
    done = []
    for w in s.workouts:
        se = s.session(w.sessionId)
        if w.sessionId == excluding_session or w.status != WorkoutStatus.done or se is None or se.status != SessionStatus.done:
            continue
        r = next((a for a in w.actual or [] if isinstance(a, RunRecord) and a.exerciseId == exercise_id), None)
        if r is not None:
            done.append((se, r))
    if not done:
        return None
    se, r = sorted(done, key=lambda x: (x[0].date, x[0].finishedAt or ""), reverse=True)[0]
    ex = s.exercise(exercise_id)
    return run_view(r, se, ex.name if ex else "跑步", f)


def last_run_at(v: LastRunView, sec: float) -> str | None:
    """「上次这个时候」: speed · incline and heart at `sec` of the last run."""
    sp = next((x for x in reversed(v.speed) if x.fromSec <= sec < x.toSec), None)
    hr = next((x for x in reversed(v.heart) if x.fromSec <= sec < x.toSec), None)
    parts = []
    if sp is not None:
        parts.append(f"{sp.label} {v.speedUnit}" + (f" · {sp.sub}" if sp.sub else ""))
    if hr is not None:
        parts.append(f"♥ {hr.label}")
    return " · ".join(parts) if parts else None


# MARK: 训练历史 · 点开一次训练

@dataclass
class DetailStat:
    value: str
    label: str


@dataclass
class SupersetRound:
    tag: str
    chips: list[str]


@dataclass
class DetailCard:
    id: str
    name: str = ""
    variant: str = ""
    total: str | None = None
    chips: list[SetChip] = field(default_factory=list)
    rounds: list[SupersetRound] = field(default_factory=list)
    run: LastRunView | None = None
    skipReason: str | None = None


@dataclass
class TrainingDetail:
    day: str
    month: str
    weekday: str
    tag: str
    feel: Feel | None
    title: str
    time: str
    stats: list[DetailStat]
    cards: list[DetailCard]


def training_detail(id: str, s: HealthState, f: TrainFormat) -> TrainingDetail | None:
    """A big date, type, feel, title and time; four numbers; one card per exercise."""
    se = s.session(id)
    if se is None or se.status != SessionStatus.done or se.type == CategoryType.yoga:
        return None
    ws = sorted((w for w in s.workouts if w.sessionId == id), key=lambda w: w.order)
    volume = 0.0
    cards = []
    for w in ws:
        c = DetailCard(w.id)
        ss = s.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
        x = s.exercise(w.exerciseId) if w.exerciseId is not None else None
        if ss is not None:
            c.name, c.variant = "超级组", f"{ss.name} · {ss.rounds} 轮"
            for i, ex in enumerate(ss.exerciseIds):
                rec = next((a for a in w.actual or [] if a.exerciseId == ex), None)
                chips = ([chip(y, f) for y in rec.sets] if isinstance(rec, SetsRepsRecord)
                         else [f"{int(y.seconds)}s" for y in rec.sets] if isinstance(rec, TimedRecord) else [])
                c.rounds.append(SupersetRound(f"A{i + 1}", chips))
        elif x is not None:
            cat = s.category(x.categoryId)
            c.name, c.variant = cat.name if cat else x.name, x.name
        if w.status != WorkoutStatus.done:
            c.skipReason = _skip(w, "跳过")
            cards.append(c)
            continue
        if w.supersetExerciseId is None and w.actual:
            rec = w.actual[0]
            if isinstance(rec, SetsRepsRecord):
                best = _best_set(rec.sets)
                c.chips = [SetChip(chip(y, f), i == best) for i, y in enumerate(rec.sets)]
                v = sum(f.display_weight(y.weightKg) * y.reps for y in rec.sets)
                volume += v
                if v > 0:
                    c.total = f"{grouped(v)} {f.weightUnit.value}"
            elif isinstance(rec, TimedRecord):
                best = _longest(rec.sets)
                c.chips = [SetChip(f"{int(y.seconds)}s", i == best) for i, y in enumerate(rec.sets)]
            elif isinstance(rec, RunRecord):
                rx = s.exercise(rec.exerciseId)
                c.run = run_view(rec, se, rx.name if rx else "跑步", f)
        cards.append(c)
    stats = [DetailStat(timer(se.activeSec or 0), "训练时长"),
             DetailStat(f"{sum(1 for w in ws if w.status == WorkoutStatus.done)} / {len(ws)}", "完成项")]
    if volume > 0:
        stats.append(DetailStat(grouped(volume), f"总量 {f.weightUnit.value}"))
    r = next((r for w in ws for r in [run_record(w)] if r is not None), None)
    if r is not None:
        stats.append(DetailStat(_g(r.distanceKm) if r.distanceKm is not None else "—", "km"))
    day, month = _day_month(se.date)
    return TrainingDetail(day, month, _weekday(se.date), TYPE_CN[se.type], se.feel,
                          f"S{se.order + 1} · {_or(se.title, TYPE_CN[se.type])}",
                          f"{f.clock(se.startedAt)} – {f.clock(se.finishedAt)}", stats, cards)


# MARK: Mine → 训练 / 饮食历史 (last 6 weeks; presets 7 days / 2 / 4 / 6 weeks / custom)

PRESET_DAYS = {"last7": 7, "last14": 14, "last28": 28, "last42": 42}
PRESET_TITLES = {"last7": "近 7 天", "last14": "近 2 周", "last28": "近 4 周", "last42": "近 6 周"}


class HistoryRange:
    def __init__(self, today: str):
        self.today = today
        self.preset: str | None = "last42"  # None = 自定义
        self.start = dates.adding(-41, today)
        self.end = today

    @property
    def earliest(self) -> str:
        """The earliest day that can be looked at: today − 6 weeks (41 days back)."""
        return dates.adding(-41, self.today)

    def set(self, preset: str) -> None:
        self.preset, self.start, self.end = preset, dates.adding(-(PRESET_DAYS[preset] - 1), self.today), self.today

    def set_custom(self) -> None:
        self.preset = None

    def _clamp(self, d: str) -> str:
        return max(self.earliest, min(self.today, d))

    def set_from(self, d: str) -> None:
        self.preset, self.start = None, self._clamp(d)
        if self.start > self.end:
            self.end = self.start

    def set_to(self, d: str) -> None:
        self.preset, self.end = None, self._clamp(d)
        if self.start > self.end:
            self.start = self.end

    def contains(self, d: str) -> bool:
        return self.start <= d <= self.end

    @property
    def days(self) -> int:
        k, d = 1, self.start
        while d < self.end:
            d = dates.adding(1, d)
            k += 1
        return k

    @property
    def note(self) -> str:
        """「10/19 — 11/29 · 42 天 · 最早可查 10/19」"""
        return f"{dates.short(self.start)} — {dates.short(self.end)} · {self.days} 天 · 最早可查 {dates.short(self.earliest)}"


@dataclass
class HistoryTag:
    text: str
    status: str  # done / skipped / planned


@dataclass
class HistoryRow:
    id: str
    type: CategoryType
    title: str
    time: str
    tags: list[HistoryTag]
    runLines: list[str]
    minutes: str


@dataclass
class HistoryGroup:
    date: str
    count: str
    rows: list[HistoryRow]


@dataclass
class TrainingHistory:
    count: int
    minutes: int
    weeklyAverage: str
    groups: list[HistoryGroup]


@dataclass
class DetailLine:
    left: str
    right: str


@dataclass
class DetailSection:
    title: str
    subtitle: str | None
    rows: list[DetailLine]


@dataclass
class SessionDetail:
    title: str
    badge: str
    subtitle: str
    sections: list[DetailSection]


def workout_name(w: Workout, s: HealthState) -> str:
    ss = s.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
    if ss is not None:
        return ss.name
    x = s.exercise(w.exerciseId) if w.exerciseId is not None else None
    cat = s.category(x.categoryId) if x is not None else None
    return cat.name if cat else "未知动作"


def _min_sec(sec: float) -> str:
    v = int(sec)
    q, r = int(v / 60), v - int(v / 60) * 60
    return f"{q:02d}:{r:02d}"


def _minutes(sec: float | None) -> str:
    return str(int(swift_round((sec or 0) / 60)))


def training_history(r: HistoryRange, s: HealthState, f: TrainFormat) -> TrainingHistory:
    xs = sorted((x for x in s.sessions if x.status == SessionStatus.done and r.contains(x.date)),
                key=lambda x: x.finishedAt if x.finishedAt is not None else x.date, reverse=True)
    groups: list[HistoryGroup] = []

    def put(se: TrainingSession, row: HistoryRow) -> None:
        d = dates.short(se.date)
        g = next((g for g in groups if g.date == d), None)
        if g is None:
            groups.append(HistoryGroup(d, "", [row]))
        else:
            g.rows.append(row)
    for se in xs:
        if se.type == CategoryType.yoga:
            tags = [HistoryTag("没做完", "skipped") if se.completed is False else HistoryTag("✓ 完成", "done")]
            if se.feel is not None:
                tags.append(HistoryTag(FEEL_CN[se.feel], "planned"))
            put(se, HistoryRow(se.id, CategoryType.yoga, f"S{se.order + 1} · 瑜伽 · {_or(se.title, _or(se.video.title if se.video else None, 'Yoga'))}",
                               f"记录于 {f.clock(se.finishedAt)}", tags, [], _minutes(se.activeSec)))
            continue
        ws = sorted((w for w in s.workouts if w.sessionId == se.id), key=lambda w: w.order)
        done = sum(1 for w in ws if w.status == WorkoutStatus.done)
        skipped = sum(1 for w in ws if w.status == WorkoutStatus.skipped)
        time = f"{f.clock(se.startedAt)}–{f.clock(se.finishedAt)}"
        rr = session_run_record(se.id, s)
        hr = average_heart(rr.heartLog) if rr is not None else None
        if hr is not None:
            time += f" · ♥ {hr} bpm"
        tags = []
        for w in ws:
            nm = workout_name(w, s)
            if w.status == WorkoutStatus.done:
                tags.append(HistoryTag(f"✓ {nm}", "done"))
            elif w.status == WorkoutStatus.skipped:
                tags.append(HistoryTag(f"✕ {nm} · {_skip(w, 'Skipped')}", "skipped"))
            else:
                tags.append(HistoryTag(f"· {nm}", "planned"))
        put(se, HistoryRow(se.id, se.type,
                           f"S{se.order + 1} · {_or(se.title, TYPE_CN[se.type])} · {done}/{len(ws)} 项" + (f" · 跳过 {skipped}" if skipped > 0 else ""),
                           time, tags,
                           [f.run_summary(x) for w in ws for x in [run_record(w)] if x is not None] if se.type == CategoryType.run else [],
                           _minutes(se.activeSec)))
    for g in groups:
        g.count = f"{len(g.rows)} 次"
    total = sum(x.activeSec or 0 for x in xs)
    return TrainingHistory(len(xs), int(swift_round(total / 60)), "%.1f" % (len(xs) / r.days * 7), groups)


def _speed_entry(e: SpeedEntry, f: TrainFormat) -> str:
    return f.speed(e.speedKmh) + (f" · {incline(e.inclinePct)}" if e.inclinePct is not None else "")


def session_detail(id: str, s: HealthState, f: TrainFormat) -> SessionDetail:
    se = s.session(id)
    if se is None:
        return SessionDetail("", "", "", [])
    if se.type == CategoryType.yoga:
        sub = f"{se.date} · 记录于 {f.clock(se.finishedAt)}"
        if se.activeSec is not None:
            sub += f" · {_minutes(se.activeSec)} min"
        if se.feel is not None:
            sub += f" · {FEEL_CN[se.feel]}"
        rows = [DetailLine("完成了吗", "没做完" if se.completed is False else "✓ 完成"), DetailLine("备注", _or(se.note, "—"))]
        v = se.video
        return SessionDetail(f"S{se.order + 1} · {_or(se.title, 'Yoga')}", TYPE_CN[CategoryType.yoga], sub,
                             [DetailSection(v.title if v else "没有视频", f"YouTube · {v.durationMin} min" if v else None, rows)])
    sub = f"{se.date} · {f.clock(se.startedAt)}–{f.clock(se.finishedAt)} · 训练 {_min_sec(se.activeSec or 0)}"
    if se.feel is not None:
        sub += f" · {FEEL_CN[se.feel]}"
    ws = sorted((w for w in s.workouts if w.sessionId == id), key=lambda w: w.order)
    sections = []
    for w in ws:
        suffix = "" if w.status == WorkoutStatus.done else " · Skipped" if w.status == WorkoutStatus.skipped else " · 未完成"
        rows: list[DetailLine] = []
        if w.status == WorkoutStatus.skipped:
            rows.append(DetailLine("原因", _skip(w, "未填写")))
        for a in w.actual or []:
            x = s.exercise(a.exerciseId)
            if isinstance(a, SetsRepsRecord):
                if w.supersetExerciseId is not None:
                    cat = s.category(x.categoryId) if x else None
                    rows.append(DetailLine(cat.name if cat else "?", x.name if x else ""))
                rows += [DetailLine(f"第 {y.setIndex + 1} 组", f"{f.weight(y.weightKg)} × {y.reps}"
                                    + (f" · RIR {y.rir}" if y.rir is not None else "") + (f" · 间隔 {rest(y.restSec)}" if y.restSec > 0 else ""))
                         for y in a.sets]
            elif isinstance(a, TimedRecord):
                def target(j: int) -> float:
                    t = x.setting if x else None
                    if not isinstance(t, TimedSetting) or not t.sets:
                        return 0
                    return t.sets[min(j, len(t.sets) - 1)].seconds * (2 if t.perSide is True else 1)
                rows += [DetailLine(f"第 {y.setIndex + 1} 组 · 目标 {hold(target(y.setIndex))}", hold(y.seconds)) for y in a.sets]
            elif isinstance(a, RunRecord):
                rows.append(DetailLine("时长", timer(a.durationSec)))
                rows.append(DetailLine("距离", f"{n(a.distanceKm)} km" if a.distanceKm is not None else "—"))
                avg, mx = average_heart(a.heartLog), max_heart(a.heartLog)
                if avg is not None and mx is not None:
                    rows.append(DetailLine("心率", f"平均 {avg} · 最高 {mx}（{len(a.heartLog)} 条记录）"))
        x = s.exercise(w.exerciseId) if w.exerciseId is not None else None
        sections.append(DetailSection(f"#{w.order + 1} · {workout_name(w, s)}{suffix}", x.name if x else None, rows))
    for r in (r for w in ws for r in [run_record(w)] if r is not None):
        sections.append(DetailSection(f"速度 · 坡度（{len(r.speedLog)} 条）", f.speed_label,
                                      [DetailLine(timer(e.atSec), _speed_entry(e, f)) for e in r.speedLog]))
        sections.append(DetailSection(f"心率（{len(r.heartLog)} 条）", "bpm", [DetailLine(timer(e.atSec), f"♥ {e.bpm}") for e in r.heartLog]))
    return SessionDetail(f"S{se.order + 1} · {_or(se.title, TYPE_EN[se.type])}", TYPE_CN[se.type], sub, sections)


@dataclass
class MealHistoryRow:
    date: str
    title: str
    detail: str
    kcal: str
    share: str


@dataclass
class MealHistory:
    averageKcal: str
    averageProtein: str
    loggedDays: str
    rows: list[MealHistoryRow]


@dataclass
class MealDayEntry:
    title: str
    items: str
    kcal: str


@dataclass
class MealDayDetail:
    title: str
    badge: str
    protein: str
    carb: str
    fat: str
    meals: list[MealDayEntry]


def _logged_meals(d: str, s: HealthState) -> list[Meal]:
    return sorted((m for m in s.meals if m.date == d and m.logged is not None), key=lambda m: s.meal_order(m.mealSession))


def _short_session(session: str, s: HealthState) -> str:
    nm = s.meal_name(session)
    return nm[:-5] if nm.endswith(" meal") else nm


def _r(v: float) -> int:
    return int(swift_round(v))


def meal_history(r: HistoryRange, s: HealthState) -> MealHistory:
    """Only logged meals; averages over the days that have records."""
    days = sorted({m.date for m in s.meals if m.logged is not None and r.contains(m.date)}, reverse=True)
    totals = [logged_total(d, s) for d in days]

    def avg(k: str) -> int:
        return _r(sum(getattr(t, k) for t in totals) / len(days)) if days else 0
    rows = []
    for d, t in zip(days, totals):
        ms, tg = _logged_meals(d, s), target(d, s)
        share = (f"{_r(t.kcal / tg.macro.kcal * 100)}% · " if tg is not None and tg.macro.kcal > 0 else "") + "kcal"
        rows.append(MealHistoryRow(d, f"{dates.short(d)} · {len(ms)} 餐",
                                   f"P {_r(t.protein)} · C {_r(t.carb)} · F {_r(t.fat)} · " + "、".join(_short_session(m.mealSession, s) for m in ms),
                                   str(_r(t.kcal)), share))
    return MealHistory(str(avg("kcal")), str(avg("protein")), f"{len(days)}/{r.days}", rows)


@dataclass
class MealWeek:
    monday: str
    title: str                 # 「11/23–11/29 · 平均 1900 kcal」
    canSave: bool              # 「保存这一周」 (from the week's Sunday on)
    rows: list[MealHistoryRow]


def meal_weeks(h: MealHistory, today: str) -> list[MealWeek]:
    """The history rows by week, newest first; the average kcal is over the week's rows that have a number."""
    from prp_backend.health.rules.diet_save import can_save_week
    weeks: dict[str, list[MealHistoryRow]] = {}
    for r in h.rows:
        weeks.setdefault(dates.monday(r.date), []).append(r)
    out = []
    for monday in sorted(weeks, reverse=True):
        rows = weeks[monday]
        kcals = []
        for r in rows:
            try:
                kcals.append(float(r.kcal.replace(",", "")))
            except ValueError:
                pass
        title = f"{dates.short(monday)}–{dates.short(dates.adding(6, monday))}"
        if kcals:
            title += f" · 平均 {int(sum(kcals) / len(kcals))} kcal"
        out.append(MealWeek(monday, title, can_save_week(monday, today), rows))
    return out


_ISO_SECONDS = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:?\d{2})")


def _logged_clock(iso: str, tz: str) -> str:
    """「 · 09:00」 in `tz`; ISO8601DateFormatter's default (no fractional seconds), else nothing."""
    if not _ISO_SECONDS.fullmatch(iso):
        return ""
    try:
        d = _dt.datetime.fromisoformat(iso.replace("Z", "+00:00"))
    except ValueError:
        return ""
    return d.astimezone(ZoneInfo(tz)).strftime(" · %H:%M")


def meal_day_detail(d: str, s: HealthState, tz: str) -> MealDayDetail:
    ms, t, tg = _logged_meals(d, s), logged_total(d, s), target(d, s)
    meals = []
    for m in ms:
        items = []
        for it in m.logged.items:
            g = s.ingredient(it.ingredientId)
            items.append((g.name if g else it.ingredientId) + " "
                         + ("适量" if it.qty is None else qty_text(it.qty) + " " + (UNIT_TEXT[g.unit.kind] if g else "")))
        meals.append(MealDayEntry(s.meal_name(m.mealSession) + _logged_clock(m.logged.loggedAt, tz), " · ".join(items),
                                  f"{_r(m.logged.macro.kcal)} kcal"))
    return MealDayDetail(dates.short(d), str(_r(t.kcal)) + (f" / {_r(tg.macro.kcal)}" if tg else "") + " kcal",
                         f"{_r(t.protein)} g", f"{_r(t.carb)} g", f"{_r(t.fat)} g", meals)
