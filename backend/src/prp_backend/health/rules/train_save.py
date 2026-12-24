"""训练结束后 (TrainSave.swift, TemplateList.swift): save the variants that went differently, save a training as a
template and add it to a day later; open saved plans to change them."""
from __future__ import annotations

from dataclasses import dataclass, field

from prp_backend.health.model import (CategoryType, DayMeals, RunRecord, RunSetting, SessionTemplate, SessionVideo,
                                      SessionStatus, SetsRepsRecord, SetsRepsSetting, TemplateItem, TimedRecord, TimedSetting,
                                      WorkoutStatus)
from prp_backend.health.rules import dates, library, plan_edit
from prp_backend.health.rules.common import RuleError, count, swift_int, swift_round, trim
from prp_backend.health.rules.diet_save import DietTemplateDraft
from prp_backend.health.rules.fmt import TrainFormat, timer
from prp_backend.health.rules.library import RunLinesForm, SetsRepsForm, TimedForm, VariantForm
from prp_backend.health.state import HealthChanges, HealthState

TYPE_CN = {CategoryType.weight: "力量", CategoryType.yoga: "瑜伽", CategoryType.run: "跑步"}


def num(v: float) -> str:
    """ExerciseHistory.number: one decimal, none when whole."""
    r = swift_round(v * 10) / 10
    return str(int(r)) if r == swift_round(r) else "%.1f" % r


def _range(lo: int, hi: int | None) -> str:
    return f"{lo}–{hi}" if hi is not None and hi > lo else str(lo)


@dataclass
class CompareRow:
    key: str
    plan: str
    actual: str
    differs: bool


@dataclass
class VariantDiff:
    workoutId: str
    exerciseId: str
    name: str                  # the exercise
    variant: str
    member: str | None         # 「超级组 A1」
    rows: list[CompareRow]
    date: str


def compare(plan, rec, rounds: int | None, f: TrainFormat) -> list[CompareRow]:
    if isinstance(plan, SetsRepsSetting) and isinstance(rec, SetsRepsRecord):
        p, sets = plan, rec.sets
        n = rounds if rounds is not None else p.sets
        lo, hi = p.reps, p.repsMax if p.repsMax is not None else p.reps
        ws = [s.weightKg for s in sets]
        w_min, w_max = min(ws, default=0), max(ws, default=0)
        plan_w = f.weight(p.weightKg) if p.weightKg > 0 else ("自重" if p.bodyweight else "待定")
        act_w = ("自重" if p.bodyweight else "0") if w_max == 0 else f.weight(w_max) if w_min == w_max \
            else f"{num(f.display_weight(w_min))}–{num(f.display_weight(w_max))} {f.weightUnit.value}"
        w_diff = any(abs(w - p.weightKg) > 0.01 for w in ws) if p.weightKg > 0 else (not p.bodyweight and w_max > 0)
        return [CompareRow("组数", str(n), str(len(sets)), len(sets) != n),
                CompareRow("次数", _range(lo, hi), "·".join(str(s.reps) for s in sets), any(s.reps < lo or s.reps > hi for s in sets)),
                CompareRow("重量", plan_w, act_w, w_diff)]
    if isinstance(plan, TimedSetting) and isinstance(rec, TimedRecord):
        n = rounds if rounds is not None else len(plan.sets)
        ps = [s.seconds for s in plan.sets]
        def planned(i: int) -> float:
            return ps[i] if i < len(ps) else (ps[-1] if ps else 0)
        return [CompareRow("组数", str(n), str(len(rec.sets)), len(rec.sets) != n),
                CompareRow("时长", "·".join(f"{int(x)}s" for x in ps), "·".join(f"{int(x.seconds)}s" for x in rec.sets),
                           any(abs(x.seconds - planned(i)) > 0.5 for i, x in enumerate(rec.sets)))]
    if isinstance(plan, RunSetting) and isinstance(rec, RunRecord):
        plan_min = sum(g.minutes for g in plan.segments)
        plan_sp = [g.speedKmh for g in plan.segments if g.speedKmh is not None]
        act_sp = [e.speedKmh for e in rec.speedLog]
        return [CompareRow("时长", f"{num(plan_min)} min", timer(rec.durationSec), abs(rec.durationSec / 60 - plan_min) >= 1),
                CompareRow("速度", "·".join(f.speed(x) for x in plan_sp) if plan_sp else "待定",
                           "·".join(f.speed(x) for x in act_sp) if act_sp else "—", bool(act_sp) and set(act_sp) != set(plan_sp))]
    return []


def diffs(session_id: str, s: HealthState, f: TrainFormat) -> list[VariantDiff]:
    """The done exercises whose record differs from their plan."""
    se = s.session(session_id)
    if se is None or se.status != SessionStatus.done:
        return []
    out = []
    for w in sorted((w for w in s.workouts if w.sessionId == session_id and w.status == WorkoutStatus.done), key=lambda w: w.order):
        ss = s.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
        for rec in w.actual or []:
            x = s.exercise(rec.exerciseId)
            if x is None:
                continue
            rows = compare(x.setting, rec, ss.rounds if ss else None, f)
            if not any(r.differs for r in rows):
                continue
            member = f"超级组 A{ss.exerciseIds.index(x.id) + 1}" if ss and x.id in ss.exerciseIds else None
            cat = s.category(x.categoryId)
            out.append(VariantDiff(w.id, x.id, cat.name if cat else x.name, x.name, member, rows, se.date))
    return out


@dataclass
class VariantSaveDraft:
    exerciseId: str
    asNew: bool
    name: str
    form: VariantForm


def variant_draft(workout_id: str, exercise_id: str, variant: str, date: str, s: HealthState, f: TrainFormat) -> VariantSaveDraft:
    """Prefilled from the record; a new variant by default, named 「原名 · 11/25」."""
    x = s.exercise(exercise_id)
    w = next((w for w in s.workouts if w.id == workout_id), None)
    rec = next((a for a in (w.actual or []) if a.exerciseId == exercise_id), None) if w else None
    p = x.setting if x else None
    form: VariantForm = SetsRepsForm()
    if isinstance(p, SetsRepsSetting) and isinstance(rec, SetsRepsRecord):
        reps = [x.reps for x in rec.sets]
        lo, hi = min(reps, default=None), max(reps, default=None)
        form = SetsRepsForm(sets=len(rec.sets), reps=lo, repsMax=hi if (hi or 0) > (lo or 0) else None,
                            weightKg=max((x.weightKg for x in rec.sets), default=None), rir=p.rir, rirMin=p.rirMin, restSec=p.restSec,
                            perSide=p.perSide is True, bodyweight=p.bodyweight is True)
    elif isinstance(p, TimedSetting) and isinstance(rec, TimedRecord):
        form = TimedForm(", ".join(str(int(x.seconds)) for x in rec.sets), p.restSec)
    elif isinstance(p, RunSetting) and isinstance(rec, RunRecord):
        lines = []
        for i, e in enumerate(rec.speedLog):
            a = e.fromSec if e.fromSec is not None else e.atSec
            b = e.toSec if e.toSec is not None else (rec.speedLog[i + 1].atSec if i + 1 < len(rec.speedLog) else rec.durationSec)
            lines.append(f"段{i + 1} {int(swift_round((b - a) / 60))} {f.speed(e.speedKmh)}" + (f" {num(e.inclinePct)}%" if e.inclinePct is not None else ""))
        form = RunLinesForm("\n".join(lines))
    return VariantSaveDraft(exercise_id, True, f"{variant} · {dates.short(date)}", form)


def planned_uses(exercise_id: str, s: HealthState) -> int:
    """Later planned trainings that use a variant (directly or in a superset)."""
    def uses(w) -> bool:
        ss = s.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
        return w.exerciseId == exercise_id or (ss is not None and exercise_id in ss.exerciseIds)
    return sum(1 for w in s.workouts if w.status == WorkoutStatus.planned and uses(w))


def save_variant(d: VariantSaveDraft, s: HealthState, new_id: str) -> tuple[HealthChanges, str]:
    """A new variant of the same exercise, or the old one with the new target and name."""
    x = s.exercise(d.exerciseId)
    if x is None:
        raise RuleError("找不到变体")
    if d.asNew:
        return library.add_variant(x.categoryId, d.name, d.form, s, new_id), new_id
    name = trim(d.name)
    if not name or count(name) > 40:
        raise RuleError("请输入变体名称")
    c = HealthChanges()
    c.exercises = [x.model_copy(deep=True, update={"setting": library.setting(d.form), "name": name})]
    return c, x.id


@dataclass
class SessionTemplateDraft:
    name: str
    type: CategoryType
    title: str
    plannedStart: str
    plannedMin: str
    items: list[TemplateItem] = field(default_factory=list)
    video: SessionVideo | None = None
    id: str | None = None


def template_draft(session_id: str, replacing: dict[str, str], s: HealthState) -> SessionTemplateDraft:
    """From a training: title, start, length (planned, else the time trained) and items; `replacing` swaps in the
    variants just saved."""
    se = s.session(session_id)
    items = [TemplateItem(exerciseId=replacing.get(w.exerciseId, w.exerciseId) if w.exerciseId else None,
                          supersetId=w.supersetExerciseId if w.exerciseId is None else None)
             for w in sorted((w for w in s.workouts if w.sessionId == session_id), key=lambda w: w.order)]
    minutes = None
    if se is not None:
        minutes = se.plannedMin if se.plannedMin is not None else (int(swift_round(se.activeSec / 60)) if se.activeSec is not None else None)
    t = se.type if se else CategoryType.weight
    return SessionTemplateDraft(name=(se.title if se else None) or TYPE_CN[t], type=t, title=(se.title if se else None) or "",
                                plannedStart=(se.plannedStart if se else None) or "", plannedMin=str(minutes) if minutes is not None else "",
                                items=items, video=se.video if se else None)


def save_template(d: SessionTemplateDraft, s: HealthState, new_id: str, now: str) -> HealthChanges:
    name = trim(d.name)
    if not name or count(name) > 40:
        raise RuleError("请输入名字")
    if d.type != CategoryType.yoga and not d.items:
        raise RuleError("至少放一个动作")
    for it in d.items:
        if it.exerciseId is not None:
            if s.exercise(it.exerciseId) is None:
                raise RuleError(f"找不到动作：{it.exerciseId}")
        elif it.supersetId is not None and s.superset(it.supersetId) is None:
            raise RuleError(f"找不到超级组：{it.supersetId}")
    start = trim(d.plannedStart)
    m = swift_int(trim(d.plannedMin))
    old = next((t for t in s.sessionTemplates if t.id == d.id), None) if d.id else None
    c = HealthChanges()
    c.sessionTemplates = [SessionTemplate(id=old.id if old else new_id, name=name, type=d.type, title=d.title or None,
                                          plannedStart=start or None, plannedMin=m if m is not None and 1 <= m <= 600 else None,
                                          video=d.video, items=list(d.items), createdAt=old.createdAt if old else now,
                                          uses=old.uses if old else 0)]
    return c


def delete_template(id: str) -> HealthChanges:
    c = HealthChanges()
    c.deleteTemplateIds = {id}
    return c


def apply(id: str, date: str, s: HealthState, today: str, new_id) -> plan_edit.PlanSaveResult:
    """新建训练 → 用保存的训练: a new training on that day, after the day's others (none is replaced)."""
    t = next((t for t in s.sessionTemplates if t.id == id), None)
    if t is None:
        raise RuleError("找不到保存的训练")
    items = []
    for i, it in enumerate(t.items):
        if it.exerciseId is not None and s.exercise(it.exerciseId) is not None:
            items.append(plan_edit.DraftItem(f"tpl{i}", it.exerciseId, None))
        elif it.supersetId is not None and s.superset(it.supersetId) is not None:
            items.append(plan_edit.DraftItem(f"tpl{i}", None, it.supersetId))
    d = plan_edit.SessionDraft(date=date, type=t.type, title=t.title or t.name, plannedStart=t.plannedStart or "",
                               plannedMin=str(t.plannedMin) if t.plannedMin is not None else "", items=items)
    if t.video:
        d.videoURL, d.videoTitle, d.videoMinutes = t.video.url, t.video.title, str(t.video.durationMin)
    r = plan_edit.save(d, s, today, new_id)
    r.changes.sessionTemplates = [t.model_copy(deep=True, update={"uses": t.uses + 1})]
    return r


def open_training(id: str, s: HealthState) -> SessionTemplateDraft | None:
    """A saved training opened to change."""
    t = next((t for t in s.sessionTemplates if t.id == id), None)
    if t is None:
        return None
    return SessionTemplateDraft(id=t.id, name=t.name, type=t.type, title=t.title or "", plannedStart=t.plannedStart or "",
                                plannedMin=str(t.plannedMin) if t.plannedMin is not None else "", video=t.video, items=list(t.items))


def open_diet(id: str, s: HealthState) -> DietTemplateDraft | None:
    """A saved meal / day / week opened to change."""
    if (t := next((t for t in s.mealTemplates if t.id == id), None)) is not None:
        return DietTemplateDraft("meal", t.name, [[DayMeals(mealSession="breakfast", items=list(t.items))]], id)
    if (t := next((t for t in s.dayTemplates if t.id == id), None)) is not None:
        return DietTemplateDraft("day", t.name, [list(t.meals)], id)
    if (t := next((t for t in s.weekTemplates if t.id == id), None)) is not None:
        return DietTemplateDraft("week", t.name, [list(d) for d in t.days], id)
    return None
