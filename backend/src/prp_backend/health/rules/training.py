"""Start and finish a training (HealthRuntime: TrainingRuntime.start / finish, deleteRecord, lastBest). The training
in progress (timer, pages, drafts) stays in the App; it sends its drafts here when 「完成」 is tapped.

Drafts and the finish input use the App's JSON: `{"strength": {"exerciseId", "sets": [{weightKg?, reps?, rir?, done,
restSec?}]}}`, `{"timed": {"exerciseId", "sets": [{target, seconds?, done}]}}`, `{"run": {"exerciseId", "log":
{speedLog, heartLog}}}`; input `{skipReasons, feel?, distanceKm, runRanges: {id: {speed: [{from, to}], heart}}}`."""
from __future__ import annotations

import math
from typing import Any

from prp_backend.health.model import (ActualSet, ActualTimedSet, CategoryType, Feel, HeartEntry, RunRecord, SessionStatus,
                                      SetsRepsRecord, SetsRepsSetting, SpeedEntry, TimedRecord, TimedSetting, Workout,
                                      WorkoutStatus)
from prp_backend.health.rules.common import RuleError, prefix, swift_round, trim_nl
from prp_backend.health.rules.library import exercise_ids
from prp_backend.health.rules.run import apply_ranges, default_ranges
from prp_backend.health.state import HealthChanges, HealthState

MAX_REASON = 200
QUICK_REASONS = ["No time", "Fatigue", "Pain / injury", "Equipment busy", "Swapped exercise"]


def _open_workouts(session_id: str, state: HealthState) -> list[Workout]:
    return sorted((w for w in state.workouts if w.sessionId == session_id and w.status != WorkoutStatus.done), key=lambda w: w.order)


def draft_for(w: Workout, state: HealthState) -> list[dict[str, Any]]:
    """Drafts prefilled from the variant: target weight (empty when 重量待定), reps = upper end, RIR = planned."""
    ss = state.superset(w.supersetExerciseId) if w.supersetExerciseId is not None else None
    out: list[dict[str, Any]] = []
    for id in exercise_ids(w, state):
        x = state.exercise(id)
        if x is None:
            continue
        s = x.setting
        if isinstance(s, SetsRepsSetting):
            n = ss.rounds if ss else s.sets
            kg = s.weightKg if s.weightKg > 0 else (0.0 if s.bodyweight else None)
            one = {"reps": s.repsMax if s.repsMax is not None else s.reps, "done": False}
            if kg is not None:
                one["weightKg"] = kg
            if s.rir is not None:
                one["rir"] = s.rir
            out.append({"strength": {"exerciseId": id, "sets": [dict(one) for _ in range(n)]}})
        elif isinstance(s, TimedSetting):
            n = ss.rounds if ss else len(s.sets)
            out.append({"timed": {"exerciseId": id, "sets": [
                {"target": s.sets[min(j, len(s.sets) - 1)].seconds * (2 if s.perSide else 1), "done": False} for j in range(n)]}})
        else:
            out.append({"run": {"exerciseId": id, "log": {"speedLog": [], "heartLog": []}}})
    return out


def start(session_id: str, state: HealthState, now: str) -> tuple[HealthChanges, list[str], dict[str, list[dict[str, Any]]]]:
    """▶ Start: the session goes 进行中 (its first start time kept). Returns the changes, the pages (open workouts in
    order) and their prefilled drafts."""
    s = state.session(session_id)
    if s is None:
        raise RuleError("找不到这次训练")
    if s.type == CategoryType.yoga:
        raise RuleError("瑜伽不用开始，做完直接记录")
    if any(x.status == SessionStatus.inProgress and x.id != session_id for x in state.sessions):
        raise RuleError("请先完成或退出当前训练")
    ws = _open_workouts(session_id, state)
    if s.status == SessionStatus.done or not ws:
        raise RuleError("已完成 ✓")
    c = HealthChanges()
    c.sessions = [s.model_copy(deep=True, update={"status": SessionStatus.inProgress, "startedAt": s.startedAt or now})]
    after = state.applying(c)
    return c, [w.id for w in ws], {w.id: draft_for(w, after) for w in ws}


def _record(r: dict[str, Any], seconds: float, inp: dict[str, Any], wid: str):
    (kind, body), = r.items()
    ex = body["exerciseId"]
    if kind == "strength":
        done = [ActualSet(setIndex=j, weightKg=x.get("weightKg") or 0, reps=x.get("reps") or 0, rir=x.get("rir"),
                          restSec=x.get("restSec") or 0) for j, x in enumerate(body["sets"]) if x.get("done")]
        return SetsRepsRecord(exerciseId=ex, sets=done) if done else None
    if kind == "timed":
        done = [ActualTimedSet(setIndex=j, seconds=x.get("seconds") or 0) for j, x in enumerate(body["sets"]) if x.get("done")]
        return TimedRecord(exerciseId=ex, sets=done) if done else None
    log = body.get("log") or {}
    speed = [SpeedEntry.model_validate(e) for e in log.get("speedLog", [])]
    heart = [HeartEntry.model_validate(e) for e in log.get("heartLog", [])]
    sec = float(math.floor(seconds))
    if not (sec > 0 or speed or heart):
        return None
    rec = RunRecord(exerciseId=ex, durationSec=sec, distanceKm=(inp.get("distanceKm") or {}).get(wid), speedLog=speed, heartLog=heart)
    typed = (inp.get("runRanges") or {}).get(wid)
    def ranges(key: str, log_: list) -> list[tuple[int, int]]:
        t = [(x["from"], x["to"]) for x in (typed or {}).get(key, [])]
        return t if typed is not None and len(t) == len(log_) else default_ranges([e.atSec for e in log_], sec)
    return apply_ranges(rec, ranges("speed", speed), ranges("heart", heart))


def finish(session_id: str, state: HealthState, drafts: dict[str, list[dict[str, Any]]], inp: dict[str, Any],
           seconds: float, now: str) -> tuple[HealthChanges, str, list[str]]:
    """Finish → Save, on the state with the session 进行中. Session → done; items with a recorded set / segment → done +
    actual; others → skipped (+ reason). PR only from `isPrTest` variants. Returns changes, toast, new PRs."""
    s = state.session(session_id)
    if s is None:
        raise RuleError("找不到这次训练")
    if s.status != SessionStatus.inProgress:
        raise RuleError("这次训练没有在进行")
    c = HealthChanges()
    cats: dict[str, Any] = {}
    prs: list[str] = []
    n_done = n_skip = 0
    for w in _open_workouts(session_id, state):
        actual = [a for a in (_record(r, seconds, inp, w.id) for r in drafts.get(w.id, [])) if a is not None]
        if not actual:
            why = trim_nl((inp.get("skipReasons") or {}).get(w.id, ""))
            w = w.model_copy(deep=True, update={"status": WorkoutStatus.skipped, "skipReason": prefix(why, MAX_REASON) or None, "actual": None})
            n_skip += 1
        else:
            w = w.model_copy(deep=True, update={"status": WorkoutStatus.done, "skipReason": None, "actual": actual})
            n_done += 1
            for a in actual:
                if not isinstance(a, SetsRepsRecord):
                    continue
                x = state.exercise(a.exerciseId)
                if x is None or not isinstance(x.setting, SetsRepsSetting) or x.setting.isPrTest is not True:
                    continue
                cat = cats.get(x.categoryId) or state.category(x.categoryId)
                if cat is None:
                    continue
                m = max((st.weightKg for st in a.sets), default=0)
                if m > 0 and m > (cat.prKg or 0):
                    cats[cat.id] = cat.model_copy(deep=True, update={"prKg": m})
                    if cat.name not in prs:
                        prs.append(cat.name)
        c.workouts.append(w)
    feel = inp.get("feel")
    c.sessions = [s.model_copy(deep=True, update={"status": SessionStatus.done, "finishedAt": now, "activeSec": swift_round(seconds),
                                                  "feel": Feel(feel) if feel else None})]
    c.categories = list(cats.values())
    n = s.order + 1
    toast = (f"Session {n} 完成 · {n_done} 项" + (f" · 跳过 {n_skip}" if n_skip else "") + (" · 新 PR：" + "、".join(prs) if prs else "")
             if n_done else f"Session {n} 已结束 · {n_skip} 项都跳过")
    return c, toast, prs


def delete_record(session_id: str, state: HealthState) -> HealthChanges:
    """History → 删除记录: done → planned; times, feel and the yoga record cleared; workouts → planned, no actual / reason."""
    c = HealthChanges()
    s = state.session(session_id)
    if s is None:
        return c
    c.sessions = [s.model_copy(deep=True, update={"status": SessionStatus.planned, "startedAt": None, "finishedAt": None,
                                                  "activeSec": None, "feel": None, "completed": None, "note": None})]
    c.workouts = [w.model_copy(deep=True, update={"status": WorkoutStatus.planned, "actual": None, "skipReason": None})
                  for w in state.workouts if w.sessionId == session_id]
    return c


def last_best(exercise_id: str, state: HealthState) -> ActualSet | None:
    """Last: the heaviest set of the most recent done workout of this variant."""
    def finished(w: Workout) -> str:
        s = state.session(w.sessionId)
        return (s.finishedAt or s.date) if s else ""
    ws = [w for w in state.workouts if w.status == WorkoutStatus.done and any(a.exerciseId == exercise_id for a in w.actual or [])]
    if not ws:
        return None
    w = max(ws, key=finished)
    r = next(a for a in w.actual if a.exerciseId == exercise_id)
    if not isinstance(r, SetsRepsRecord):
        return None
    best = None
    for x in r.sets:
        best = x if best is None or x.weightKg > best.weightKg else best
    return best
