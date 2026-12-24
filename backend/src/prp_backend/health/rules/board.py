"""Page content (ported from the App's TrainBoard, DietBoard, CalendarWindow and TemplateList, checked against the Swift
golden cases): the calendar window and its steps, the Train page, the Diet page and Mine → 模板. Field names are the App's
struct names; the App decodes this JSON directly. None = the App's nil."""
from __future__ import annotations

import datetime as _dt
from dataclasses import dataclass, field
from zoneinfo import ZoneInfo

from prp_backend.health.model import (CategoryType, Feel, PortionItem, RunRecord, RunSetting, SessionStatus, SetsRepsRecord,
                                      SetsRepsSetting, TimedRecord, TimedSetting, TrainingSession, UnitKind, Workout,
                                      WorkoutStatus)
from prp_backend.health.rules import dates, diet, plan_edit, yoga
from prp_backend.health.rules.common import swift_round
from prp_backend.health.rules.fmt import TrainFormat, hold, range_text, rest
from prp_backend.health.rules.history import grouped, session_run_record
from prp_backend.health.rules.library import exercise_ids
from prp_backend.health.rules.run import average_heart
from prp_backend.health.state import HealthState

WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
TYPE_TAG = {CategoryType.weight: "WEIGHT", CategoryType.yoga: "YOGA", CategoryType.run: "RUN"}
TYPE_EN = {CategoryType.weight: "Weight", CategoryType.yoga: "Yoga", CategoryType.run: "Run"}
TYPE_CN = {CategoryType.weight: "力量", CategoryType.yoga: "瑜伽", CategoryType.run: "跑步"}
FEEL_CN = {Feel.easy: "轻松", Feel.steady: "适中", Feel.hard: "吃力"}
FORWARD_DAYS = 14
BACKWARD_DAYS = 14
EMPTY_DAY = "没有训练 · 休息日"


def _int(v: float) -> int:
    return int(swift_round(v))


def weekday_name(d: str) -> str:
    return WEEKDAYS[dates.weekday(d) - 1]


# MARK: calendar window (Spec「展示日期范围」)

@dataclass
class Step:
    weekStart: str | None = None
    selected: str | None = None
    message: str | None = None


@dataclass
class CalendarWindow:
    """Forward to today + 14; back to today − 14, or to the earliest record if that is later. Weeks run Monday–Sunday."""
    today: str
    minDate: str
    maxDate: str

    @staticmethod
    def earliest_record(s: HealthState) -> str | None:
        xs = ([x.date for x in s.sessions if x.status != SessionStatus.planned] + [m.date for m in s.meals if m.is_logged]
              + [w.date for w in s.weights])
        return min(xs) if xs else None

    @classmethod
    def make(cls, today: str, s: HealthState) -> "CalendarWindow":
        hi = dates.adding(FORWARD_DAYS, today)
        lo = dates.adding(-BACKWARD_DAYS, today)
        first = cls.earliest_record(s)
        low = (min(first, today) if first > lo else lo) if first is not None else today
        return cls(today, low, hi)

    def contains(self, d: str) -> bool:
        return self.minDate <= d <= self.maxDate

    def days(self, week_start: str) -> list[str]:
        return [dates.adding(i, week_start) for i in range(7)]

    def clamp_week(self, d: str) -> str:
        ws, hi, lo = dates.monday(d), dates.monday(self.maxDate), dates.monday(self.minDate)
        return hi if ws > hi else lo if ws < lo else ws

    def first_selectable(self, ws: str) -> str:
        return next((d for d in self.days(ws) if self.contains(d)), ws)

    def step(self, week_start: str, by: int) -> Step:
        x = self.clamp_week(dates.adding(by, week_start))
        if x == week_start:
            return Step(message=f"最多显示到 {dates.short(self.maxDate)}（未来 2 周）" if by > 0
                        else f"最早显示到 {dates.short(self.minDate)}（过去 2 周，更早的在 Mine 里看）")
        return Step(weekStart=x, selected=self.first_selectable(x))


@dataclass
class DayCell:
    date: str
    weekday: str
    day: str
    label: str
    progress: str | None
    complete: bool
    enabled: bool
    selected: bool


@dataclass
class DayHeader:
    title: str
    summary: str


# MARK: Train page

@dataclass
class TodayRowAction:
    kind: str                       # start | resume | record | wait | done
    text: str | None = None         # wait: 「等 S2 结束」


@dataclass
class TodayRow:
    id: str
    label: str
    action: TodayRowAction


@dataclass
class TodayCard:
    dateLabel: str
    typeTags: str | None
    heading: str
    line: str
    action: str                     # sessions | allDone | importPlan
    next: str | None
    complete: bool
    rows: list[TodayRow] = field(default_factory=list)


@dataclass
class SupersetRow:
    tag: str
    title: str
    detail: str


@dataclass
class WorkoutCard:
    id: str
    tag: str
    title: str
    status: str                     # planned | inProgress | done | skipped
    variant: str | None = None
    setting: str | None = None
    segments: list[str] = field(default_factory=list)
    supersetRows: list[SupersetRow] = field(default_factory=list)
    supersetFooter: str | None = None
    actual: str | None = None
    reason: str | None = None


@dataclass
class VideoLine:
    title: str
    detail: str
    url: str


@dataclass
class SessionCard:
    id: str
    tag: str
    title: str
    info: str
    status: str
    button: str | None              # start | resume
    workouts: list[WorkoutCard]
    editable: bool = False
    edited: bool = False
    waiting: str | None = None
    video: VideoLine | None = None
    yoga: bool = False
    record: str | None = None
    note: str | None = None
    canRecord: bool = False


def estimated_seconds(w: Workout, s: HealthState) -> float:
    """Spec estSec: setsReps sets × (40 s + rest); superset rounds × 40 s per variant + rounds × rest; timed Σ(seconds +
    rest); run Σ minutes × 60."""
    ss = s.superset(w.supersetExerciseId) if w.supersetExerciseId else None
    t = ss.rounds * (ss.restBetweenRoundsSec or 0) if ss else 0.0
    for id in exercise_ids(w, s):
        x = s.exercise(id)
        if x is None:
            continue
        st = x.setting
        if isinstance(st, SetsRepsSetting):
            t += ss.rounds * 40 if ss else st.sets * (40 + st.restSec)
        elif isinstance(st, TimedSetting):
            t += sum(z.seconds + (st.restSec or 0) for z in st.sets)
        elif isinstance(st, RunSetting):
            t += sum(g.minutes * 60 for g in st.segments)
    return t


def yoga_record_text(s: TrainingSession) -> str | None:
    if s.type != CategoryType.yoga or s.status != SessionStatus.done:
        return None
    return " · ".join(["没做完" if s.completed is False else "✓ 完成"] + ([FEEL_CN[s.feel]] if s.feel else []))


class TrainBoard:
    """Read-only Train page content (Spec「Train 页」)."""

    def __init__(self, state: HealthState, today: str, active_session_id: str | None, format: TrainFormat):
        self.s, self.today, self.active, self.f = state, today, active_session_id, format

    def session_list(self, d: str) -> list[TrainingSession]:
        return sorted((x for x in self.s.sessions if x.date == d), key=lambda x: x.order)

    def workouts(self, session_id: str) -> list[Workout]:
        return sorted((w for w in self.s.workouts if w.sessionId == session_id), key=lambda w: w.order)

    def title(self, x: TrainingSession) -> str:
        return x.title if x.title is not None else TYPE_EN[x.type]

    @staticmethod
    def plural(n: int, word: str) -> str:
        return f"{n} {word}{'' if n == 1 else 's'}"

    def remaining_minutes(self, x: TrainingSession) -> int:
        return _int(sum(estimated_seconds(w, self.s) for w in self.workouts(x.id) if w.status != WorkoutStatus.done) / 60)

    def planned_length(self, x: TrainingSession) -> str:
        if x.plannedMin is not None:
            return range_text(float(x.plannedMin), float(x.plannedMinMax) if x.plannedMinMax is not None else None) + " min"
        return f"~{self.remaining_minutes(x)} min"

    @property
    def running(self) -> TrainingSession | None:
        if self.active is not None and (r := self.s.session(self.active)) is not None:
            return r
        return next((x for x in self.s.sessions if x.status == SessionStatus.inProgress), None)

    def row_action(self, x: TrainingSession) -> TodayRowAction:
        if x.status == SessionStatus.done:
            return TodayRowAction("done")
        if x.type == CategoryType.yoga:
            return TodayRowAction("record")
        r = self.running
        if r is not None:
            if r.id == x.id:
                return TodayRowAction("resume")
            return TodayRowAction("wait", f"等 S{r.order + 1} 结束" if r.date == x.date else "等进行中的训练结束")
        return TodayRowAction("start")

    def today_card(self) -> TodayCard:
        ss = self.session_list(self.today)
        todo = [x for x in ss if x.status != SessionStatus.done]
        n_w = sum(len(self.workouts(x.id)) for x in ss)
        action = "importPlan" if not ss else "allDone" if not todo else "sessions"
        if not ss:
            line = "导入一份训练计划"
        else:
            line = " · ".join(f"S{x.order + 1} {self.title(x)}"
                              + (" ✓" if x.status == SessionStatus.done else " ●" if x.status == SessionStatus.inProgress else "")
                              for x in ss)
        nxt = None
        if todo:
            n = todo[0]
            length = (range_text(float(n.plannedMin), float(n.plannedMinMax) if n.plannedMinMax is not None else None)
                      if n.plannedMin is not None else f"~{self.remaining_minutes(n)}")
            nxt = ("Next: " + (f"{n.plannedStart} · " if n.plannedStart is not None else "")
                   + (n.title if n.title is not None else f"Session {n.order + 1}") + " · " + length + " min")
        return TodayCard(
            dateLabel=f"Today · {dates.short(self.today)}",
            typeTags=" · ".join(TYPE_TAG[x.type] for x in ss) if ss else None,
            heading="No training today" if not ss else f"{self.plural(len(ss), 'session')} · {self.plural(n_w, 'exercise')}",
            line=line, action=action, next=nxt, complete=bool(ss) and not todo,
            rows=[TodayRow(x.id, f"S{x.order + 1} {self.title(x)}", self.row_action(x)) for x in ss])

    def week_cells(self, week_start: str, selected: str, window: CalendarWindow) -> list[DayCell]:
        out = []
        for d in window.days(week_start):
            xs = self.session_list(d)
            done = sum(1 for x in xs if x.status == SessionStatus.done)
            complete = bool(xs) and done == len(xs)
            types: list[CategoryType] = []
            for x in xs:
                if x.type not in types:
                    types.append(x.type)
            out.append(DayCell(date=d, weekday=weekday_name(d), day=str(int(d[-2:])),
                               label="—" if not xs else ("✓ " if complete else "") + "+".join(TYPE_CN[t] for t in types),
                               progress=None if not xs else f"{done}/{len(xs)}", complete=complete,
                               enabled=window.contains(d), selected=d == selected))
        return out

    def day_header(self, d: str) -> DayHeader:
        xs = self.session_list(d)
        return DayHeader(title="今天" if d == self.today else dates.short(d),
                         summary="这一天尚未安排" if not xs
                         else f"{sum(1 for x in xs if x.status == SessionStatus.done)}/{len(xs)} sessions done")

    def sessions(self, d: str) -> list[SessionCard]:
        return [self.session_card(x) for x in self.session_list(d)]

    def session_card(self, x: TrainingSession) -> SessionCard:
        if x.type == CategoryType.yoga:
            return self.yoga_card(x)
        f = self.f
        ws = self.workouts(x.id)
        n_done = sum(1 for w in ws if w.status == WorkoutStatus.done)
        n_skip = sum(1 for w in ws if w.status == WorkoutStatus.skipped)
        if x.status == SessionStatus.done:
            p = [f"{n_done}/{len(ws)} done"]
            if n_skip > 0:
                p.append(f"{n_skip} skipped")
            p.append(f"{f.clock(x.startedAt)}–{f.clock(x.finishedAt)}")
            p.append(f"{_int((x.activeSec or 0) / 60)} min")
            r = session_run_record(x.id, self.s)
            hr = average_heart(r.heartLog) if r is not None else None
            if hr is not None:
                p.append(f"♥ {hr} bpm")
            if x.feel is not None:
                p.append(FEEL_CN[x.feel])
            info = " · ".join(p)
        elif x.status == SessionStatus.inProgress:
            info = f"Started {f.clock(x.startedAt)} · {n_done}/{len(ws)} done"
        else:
            info = (f"{x.plannedStart} · " if x.plannedStart is not None else "") + self.planned_length(x)
        button = waiting = None
        running = self.running
        if x.status == SessionStatus.inProgress and x.date != self.today and running is not None and running.id == x.id:
            button = "resume"                                   # an earlier day's training left in progress (2026-12-14)
        elif x.date == self.today and x.status != SessionStatus.done:
            a = self.row_action(x)
            if a.kind in ("resume", "start"):
                button = a.kind
            elif a.kind == "wait" and running is not None:
                waiting = f"S{running.order + 1} 进行中"
        return SessionCard(
            id=x.id, tag=f"SESSION {x.order + 1} · {TYPE_TAG[x.type]}", title=f"{self.title(x)} · {self.plural(len(ws), 'exercise')}",
            info=info, status="done" if x.status == SessionStatus.done else "inProgress" if x.status == SessionStatus.inProgress else "planned",
            button=button, workouts=[self.workout_card(w) for w in ws],
            editable=plan_edit.can_edit(x, self.active), edited=x.editedManually is True, waiting=waiting)

    def yoga_card(self, x: TrainingSession) -> SessionCard:
        """Yoga: no workouts, no Start; 「在 YouTube 打开」 and 「记录」 (today or earlier)."""
        if x.status == SessionStatus.done:
            at = f"记录于 {self.f.clock(x.finishedAt)}"
            info = f"{_int(x.activeSec / 60)} min · {at}" if x.activeSec is not None else at
        else:
            info = ((f"{x.plannedStart} · " if x.plannedStart is not None else "")
                    + (f"{x.video.durationMin} min" if x.video is not None else self.planned_length(x)))
        return SessionCard(
            id=x.id, tag=f"SESSION {x.order + 1} · YOGA", title=self.title(x), info=info,
            status="done" if x.status == SessionStatus.done else "planned", button=None, workouts=[], yoga=True,
            video=VideoLine(x.video.title, f"YouTube · {x.video.durationMin} min", x.video.url) if x.video is not None else None,
            record=yoga_record_text(x), note=x.note if x.status == SessionStatus.done else None,
            canRecord=yoga.can_record(x, self.today), editable=plan_edit.can_edit(x, self.active), edited=x.editedManually is True)

    def workout_card(self, w: Workout) -> WorkoutCard:
        s, f = self.s, self.f
        status = "done" if w.status == WorkoutStatus.done else "skipped" if w.status == WorkoutStatus.skipped else "planned"
        card = WorkoutCard(id=w.id, tag=f"#{w.order + 1}", title="未知动作", status=status)
        if w.supersetExerciseId is not None:
            card.tag += " · SUPERSET"
            ss = s.superset(w.supersetExerciseId)
            card.title = ss.name if ss is not None else "超级组"
            if ss is not None:
                rows = []
                for k, id in enumerate(ss.exerciseIds):
                    e = s.exercise(id)
                    c = s.category(e.categoryId) if e is not None else None
                    rows.append(SupersetRow(f"A{k + 1}", c.name if c is not None else "?",
                                            f"{e.name} · {f.setting(e.setting, ss.rounds)}" if e is not None else ""))
                card.supersetRows = rows
                card.supersetFooter = f"超级组 · {ss.rounds} 轮 · 每轮休息 {rest(ss.restBetweenRoundsSec or 0)}"
        elif w.exerciseId is not None and (x := s.exercise(w.exerciseId)) is not None:
            c = s.category(x.categoryId)
            card.title = c.name if c is not None else "未知动作"
            card.variant = x.name
            card.setting = f.setting(x.setting)
            if isinstance(x.setting, RunSetting):
                card.segments = [f.segment(g) for g in x.setting.segments]
        if w.status == WorkoutStatus.done:
            card.actual = self.actual_text(w)
        if w.status == WorkoutStatus.skipped:
            card.reason = w.skipReason if w.skipReason else "未填写"
        return card

    def actual_text(self, w: Workout) -> str:
        """Done summary: sets and best set / total hold / run paces (Spec「Workout 卡片」)."""
        f = self.f
        parts = []
        records = w.actual or []
        if any(isinstance(r, SetsRepsRecord) for r in records):
            sets = [x for r in records if isinstance(r, SetsRepsRecord) for x in r.sets]
            best = None
            for x in sets:
                if best is None or x.weightKg > best.weightKg or (x.weightKg == best.weightKg and x.reps > best.reps):
                    best = x
            parts.append(f"{len(sets)} 组" + (f" · 最佳 {f.weight(best.weightKg)}×{best.reps}" if best is not None else ""))
        if any(isinstance(r, TimedRecord) for r in records):
            timed = [x for r in records if isinstance(r, TimedRecord) for x in r.sets]
            parts.append(f"{len(timed)} 组 · 共 {hold(sum(x.seconds for x in timed))}")
        for r in records:
            if isinstance(r, RunRecord):
                parts.append(f.run_summary(r))
        return " · ".join(parts) if parts else "—"


# MARK: Diet page

@dataclass
class IntakeCard:
    label: str
    dateText: str
    kcal: str
    target: str
    protein: str
    carb: str
    fat: str


@dataclass
class MealRow:
    name: str
    qty: str
    unit: str
    supplement: bool


@dataclass
class MealCard:
    id: str
    session: str
    kind: str                       # meal | none | skipped
    name: str
    subtitle: str | None = None
    note: str | None = None
    status: str = ""
    logged: bool = False
    canSkip: bool = False
    rows: list[MealRow] = field(default_factory=list)
    empty: str | None = None
    dirty: bool = False
    kcal: str = "0"
    pcf: str = ""
    button: str = ""


class DietBoard:
    def __init__(self, state: HealthState, today: str, time_zone: str = "Asia/Tokyo"):
        self.s, self.today, self.tz = state, today, time_zone

    @property
    def has_plan(self) -> bool:
        """Without a total macro target the page shows 「暂无饮食计划」."""
        return self.s.macroTarget is not None

    def day_word(self, d: str) -> str:
        return "今天" if d == self.today else dates.short(d) + " "

    def intake(self, d: str) -> IntakeCard:
        n, t = diet.logged_total(d, self.s), diet.target(d, self.s)
        def g(v: float) -> str:
            return f"{_int(v)} g"
        return IntakeCard(label="计划 · 尚未开始" if d > self.today else "已摄入",
                          dateText=("今天 · " if d == self.today else "") + dates.short(d), kcal=diet.kcal_text(n.kcal),
                          target=(f"/ {diet.kcal_text(t.macro.kcal)} kcal" + (" · 当日设定" if t.isDaily else "")) if t else "",
                          protein=g(n.protein), carb=g(n.carb), fat=g(n.fat))

    def cards(self, d: str) -> list[MealCard]:
        """One card per shown 餐次 (hidden ones are left out), in the 餐次 order."""
        return [self.card(t.id, d) for t in self.s.visible_meal_types]

    def clock(self, iso: str) -> str:
        try:
            x = _dt.datetime.fromisoformat(iso.replace("Z", "+00:00"))
        except ValueError:
            return ""
        if x.tzinfo is None or x.microsecond:
            return ""
        x = x.astimezone(ZoneInfo(self.tz))
        return f" · {x.hour:02d}:{x.minute:02d}"

    def card(self, session: str, d: str) -> MealCard:
        id, name = f"{d}:{session}", self.s.meal_name(session)
        m = next((m for m in self.s.meals if m.id == id), None)
        if m is None:
            return MealCard(id=id, session=session, kind="none", name=name, subtitle="没有 · 这餐不进食")
        if m.skipped is True and not m.is_logged:
            return MealCard(id=id, session=session, kind="skipped", name=name, subtitle=f"{self.day_word(d)}跳过 · 不进食")
        items: list[PortionItem] = m.logged.items if m.logged is not None else m.items
        n = m.logged.macro if m.logged is not None else diet.macro_of(items, self.s)
        rows = []
        for it in items:
            g = self.s.ingredient(it.ingredientId)
            unit = "" if it.qty is None else (diet.UNIT_TEXT[UnitKind(g.unit.kind)] if g is not None else "")
            rows.append(MealRow(name=g.name if g is not None else it.ingredientId, qty=diet.qty_text(it.qty), unit=unit,
                                supplement=g is not None and g.category.value == "supplement"))
        return MealCard(
            id=id, session=session, kind="meal", name=name, note=m.note, logged=m.is_logged,
            status=("✓ Logged" + self.clock(m.logged.loggedAt)) if m.logged is not None else "Planned",
            canSkip=not m.is_logged, rows=rows, empty="还没有食材 · 点 Edit 添加" if not items else None,
            dirty=m.logged is not None and m.logged.items != m.items, kcal=diet.kcal_text(n.kcal),
            pcf=f"P {_int(n.protein)} · C {_int(n.carb)} · F {_int(n.fat)}", button="Undo" if m.is_logged else "Log ✓")

    def week_cells(self, week_start: str, selected: str, window: CalendarWindow) -> list[DayCell]:
        """Diet week strip: logged kcal, else 今天 / —."""
        out = []
        for d in window.days(week_start):
            k = diet.logged_total(d, self.s).kcal
            out.append(DayCell(date=d, weekday=weekday_name(d), day=str(int(d[-2:])),
                               label=f"{diet.kcal_text(k)} kcal" if k > 0 else "今天" if d == self.today else "—", progress=None,
                               complete=k > 0, enabled=window.contains(d), selected=d == selected))
        return out


# MARK: Mine → 模板 (mock v7 §9)

@dataclass
class TemplateRow:
    id: str
    name: str
    detail: str


@dataclass
class TemplateRows:
    training: list[TemplateRow]
    meals: list[TemplateRow]
    days: list[TemplateRow]
    weeks: list[TemplateRow]
    macroWeeks: list[TemplateRow]


@dataclass
class MacroWeekCard:
    id: str
    name: str
    average: str                    # 「平均 2,029 kcal」
    bars: list[float]               # 7 heights, 0…1
    saved: str


@dataclass
class TemplateCard:
    id: str
    name: str
    type: CategoryType
    tag: str
    minutes: str
    lines: list[str]
    more: int
    saved: str
    uses: str


def saved_text(at: str) -> str:
    return f"{dates.short(at[:10])} 存"


def macro_week_cards(s: HealthState) -> list[MacroWeekCard]:
    total = s.macroTarget.macro.kcal if s.macroTarget is not None else 0
    out = []
    for t in s.macroWeekTemplates:
        k = [(t.days[i].kcal if i < len(t.days) and t.days[i] is not None else total) for i in range(7)]
        hi = max(k)
        out.append(MacroWeekCard(id=t.id, name=t.name, average=f"平均 {grouped(sum(k) / 7)} kcal",
                                 bars=[v / hi if hi > 0 else 0 for v in k], saved=saved_text(t.createdAt)))
    return out


def template_cards(s: HealthState) -> list[TemplateCard]:
    """新建训练 → 用保存的训练: each saved training with its first 3 items."""
    out = []
    for t in s.sessionTemplates:
        lines = []
        for it in t.items:
            if it.exerciseId is not None and (x := s.exercise(it.exerciseId)) is not None:
                c = s.category(x.categoryId)
                lines.append(f"{c.name if c is not None else ''} · {x.name}")
            elif it.supersetId is not None and (ss := s.superset(it.supersetId)) is not None:
                lines.append(f"超级组 · {ss.name}")
            else:
                lines.append("已删除")
        if t.video is not None:
            lines.append(f"▶ {t.video.title}")
        out.append(TemplateCard(id=t.id, name=t.name, type=t.type, tag=TYPE_CN[t.type],
                                minutes=f"{t.plannedMin} min" if t.plannedMin is not None else "", lines=lines[:3],
                                more=max(0, len(lines) - 3), saved=saved_text(t.createdAt),
                                uses=f"用过 {t.uses} 次" if t.uses > 0 else ""))
    return out


def template_rows(s: HealthState) -> TemplateRows:
    def kcal(items: list[PortionItem]) -> str:
        return f"{_int(diet.macro_of(items, s).kcal)} kcal"
    return TemplateRows(
        training=[TemplateRow(t.id, t.name, " · ".join([TYPE_CN[t.type], f"{len(t.items)} 项"]
                                                       + ([f"{t.plannedMin} min"] if t.plannedMin is not None else [])
                                                       + [saved_text(t.createdAt)])) for t in s.sessionTemplates],
        meals=[TemplateRow(t.id, t.name, f"{kcal(t.items)} · {saved_text(t.createdAt)}") for t in s.mealTemplates],
        days=[TemplateRow(t.id, t.name, f"{len(t.meals)} 餐 · {kcal([i for m in t.meals for i in m.items])} · {saved_text(t.createdAt)}")
              for t in s.dayTemplates],
        weeks=[TemplateRow(t.id, t.name, f"{sum(len(d) for d in t.days)} 餐 · {saved_text(t.createdAt)}") for t in s.weekTemplates],
        macroWeeks=[TemplateRow(c.id, c.name, f"{c.average} · {c.saved}") for c in macro_week_cards(s)])
