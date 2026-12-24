"""Health import / export, ported from Packages/PRPHealth/Sources/HealthExchange (HealthImport, ImportValidator,
HealthExport). Import: `parse` checks a prp_library / prp_plan file against the current state (raises `ImportError`),
`preview` is what the import page shows, `changes` is what 「确认导入」 writes. Export: `records` builds the
prp_records file. Parity with Swift is checked in tests/test_rules_golden_exchange.py."""
import json
import math
import re
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Generic, TypeVar

from pydantic import ValidationError

from .model import (CategoryType, DailyMacroTarget, Exercise, ExerciseCategory, Ingredient, IngredientCategory,
                    IngredientUnit, Macro, MacroTag, MacroTarget, Meal, MealStatus, MealType, PortionItem, SessionStatus,
                    SessionVideo, SupersetExercise, TrainingSession, UnitKind, Workout, meal_id,
                    youtube_video_id)
from .rules import dates
from .rules.common import count, plain, swift_round, trim
from .rules.dates import DateRange
from .rules.diet import kcal, kcal_matches, macro_of, qty_valid
from .state import HealthChanges, HealthState

T = TypeVar("T")

MAX_BYTES = 2_000_000
SCHEMA_VERSION = 5  # yoga = one video and run = timer + logs (2026-11-29); older files are refused


class HealthFileType(str, Enum):
    library = "prp_library"
    plan = "prp_plan"


class ImportError(Exception):  # noqa: A001 - the Swift name
    """The whole file is rejected. `missing` lists unresolved references (`exercise:…`, `superset:…`, `ingredient:…`);
    `ids` lists session / workout ids that clash with training already started or done in the App."""

    def __init__(self, message: str, missing: list[str] | None = None, ids: list[str] | None = None):
        super().__init__(message)
        self.message = message
        self.missing = missing or []
        self.ids = ids or []


@dataclass
class LibraryBundle:
    categories: list[ExerciseCategory] = field(default_factory=list)
    exercises: list[Exercise] = field(default_factory=list)
    supersets: list[SupersetExercise] = field(default_factory=list)
    ingredients: list[Ingredient] = field(default_factory=list)

    @property
    def count(self) -> int:
        return len(self.categories) + len(self.exercises) + len(self.supersets) + len(self.ingredients)


@dataclass
class ParsedImport:
    type: HealthFileType
    library: LibraryBundle = field(default_factory=LibraryBundle)
    sessions: list[TrainingSession] = field(default_factory=list)
    workouts: list[Workout] = field(default_factory=list)
    meals: list[Meal] = field(default_factory=list)
    dailyTargets: list[DailyMacroTarget] = field(default_factory=list)
    macroTarget: MacroTarget | None = None
    mealTypes: list[MealType] = field(default_factory=list)  # 餐次 the App does not have yet, created on import


# MARK: loose JSON (JSONValue.swift): null reads as missing, numbers must be finite, booleans are not numbers

def _get(v: Any, k: str) -> Any:
    return v.get(k) if isinstance(v, dict) else None


def _string(v: Any) -> str | None:
    return v if isinstance(v, str) else None


def _number(v: Any) -> float | None:
    if isinstance(v, bool) or not isinstance(v, (int, float)):
        return None
    try:
        f = float(v)
    except OverflowError:
        return None
    return f if math.isfinite(f) else None


def _int(v: Any) -> int | None:
    n = _number(v)
    return int(n) if n is not None and n == swift_round(n) and abs(n) < 1e9 else None


def _array(v: Any) -> list[Any] | None:
    return v if isinstance(v, list) else None


def _text_ok(v: Any) -> bool:
    s = _string(v)
    return s is not None and s != "" and count(s) <= 100


def _str(v: Any, mx: int = 100) -> bool:
    return v is None or (isinstance(v, str) and count(v) <= mx)


def _int_in(v: Any, a: int, b: int) -> bool:
    n = _int(v)
    return n is not None and a <= n <= b


def _num_in(v: Any, a: float, b: float) -> bool:
    n = _number(v)
    return n is not None and a <= n <= b


def _opt(v: Any, f: Callable[[Any], bool]) -> bool:
    return v is None or f(v)


def _bool(v: Any) -> bool:
    return v is None or isinstance(v, bool)


def _planned_only(v: Any) -> bool:
    return v is None or v == "planned"


_MEAL_TYPE_ID = re.compile(r"[A-Za-z0-9_-]{1,40}")
_CLOCK = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")


def meal_type_id_ok(s: str) -> bool:
    return _MEAL_TYPE_ID.fullmatch(s) is not None


def _enum(cls: type[Any], v: Any) -> Any:
    try:
        return cls(v) if isinstance(v, str) else None
    except ValueError:
        return None


def _decode(cls: type[Any], v: Any) -> Any:
    try:
        return cls.model_validate(v)
    except (ValidationError, ValueError, TypeError):
        return None


def _reject_constant(_: str) -> Any:
    raise ValueError("not JSON")


def _setting_ok(s: Any) -> bool:
    t = _get(s, "type")
    g = lambda k: _get(s, k)  # noqa: E731
    if t == "setsReps":
        reps = _int(g("reps"))
        if not (_int_in(g("sets"), 1, 20) and _int_in(g("reps"), 1, 200) and reps is not None):
            return False
        rir = _int(g("rir"))
        return (_opt(g("repsMax"), lambda v: _int_in(v, reps + 1, 200)) and _num_in(g("weightKg"), 0, 1000)
                and _opt(g("rir"), lambda v: _int_in(v, 0, 10))
                and _opt(g("rirMin"), lambda v: rir is not None and _int_in(v, 0, rir - 1))
                and _num_in(g("restSec"), 0, 1800) and _bool(g("perSide")) and _bool(g("bodyweight")) and _bool(g("isPrTest")))
    if t == "timed":
        sets = _array(g("sets"))
        if sets is None or not 1 <= len(sets) <= 60 or not all(_num_in(_get(x, "seconds"), 1, 3600) for x in sets):
            return False
        shortest = min(_number(_get(x, "seconds")) or 0 for x in sets)
        return (_opt(g("secondsMin"), lambda v: _num_in(v, 1, shortest)) and _opt(g("restSec"), lambda v: _num_in(v, 0, 1800))
                and _bool(g("perSide")))
    if t == "run":
        segs = _array(g("segments"))
        if segs is None or not 1 <= len(segs) <= 30:
            return False

        def seg_ok(x: Any) -> bool:
            if not (_text_ok(_get(x, "name")) and _num_in(_get(x, "minutes"), 0.1, 300)):
                return False
            minutes = _number(_get(x, "minutes"))
            return (_opt(_get(x, "minutesMax"), lambda v: _num_in(v, minutes, 300))
                    and _opt(_get(x, "speedKmh"), lambda v: _num_in(v, 1, 25))
                    and _opt(_get(x, "inclinePct"), lambda v: _num_in(v, 0, 15)) and _str(_get(x, "note")))
        return all(seg_ok(x) for x in segs)
    return False


class _Validator:
    """Field checks and limits follow the mock's validateHealth (confirmed by the user, answer 5)."""

    def __init__(self, state: HealthState):
        self.state = state
        self.seen: set[str] = set()

    @staticmethod
    def fail(m: str) -> ImportError:
        return ImportError(m)

    def arr(self, v: Any, name: str, mx: int) -> list[Any]:
        if v is None:
            return []
        a = _array(v)
        if a is None or len(a) > mx:
            raise self.fail(f"{name} 需为数组（最多 {mx} 条）")
        return a

    def uid(self, v: Any, kind: str) -> str:
        if not _text_ok(v):
            raise self.fail(f"{kind} 缺少 id")
        if v in self.seen:
            raise self.fail(f"id 重复：{v}")
        self.seen.add(v)
        return v

    # MARK: file

    def parse(self, data: bytes) -> ParsedImport:
        if len(data) > MAX_BYTES:
            raise self.fail("文件需小于 2 MB")
        try:
            p = json.loads(data.decode("utf-8"), parse_constant=_reject_constant)
        except (ValueError, UnicodeDecodeError):
            raise self.fail("不是有效的 JSON") from None
        t = _enum(HealthFileType, _get(p, "type"))
        if _int(_get(p, "schemaVersion")) != SCHEMA_VERSION or t is None:
            raise self.fail(f"需要 schemaVersion: {SCHEMA_VERSION}，type 为 prp_library 或 prp_plan")
        out = ParsedImport(type=t)
        lib = p if t == HealthFileType.library else (_get(p, "library") if _get(p, "library") is not None else {})
        out.library = self.library(lib)
        if t == HealthFileType.library:
            if out.library.count == 0:
                raise self.fail("文件中没有动作或食材")
            return out
        self.plan(p, out)
        if not out.sessions and not out.meals and not out.dailyTargets and out.library.count == 0:
            raise self.fail("文件中没有可导入的计划")
        return out

    # MARK: library (Spec 导入 #4)

    def library(self, lib: Any) -> LibraryBundle:
        out = LibraryBundle()
        for c in self.arr(_get(lib, "categories"), "categories", 500):
            id = self.uid(_get(c, "id"), "category")
            name = _get(c, "name")
            t = _enum(CategoryType, _get(c, "type"))
            tm = _array(_get(c, "targetMuscle"))
            if not (_text_ok(name) and t is not None and tm is not None and len(tm) <= 10 and all(_text_ok(x) for x in tm)
                    and _str(_get(c, "cue")) and _opt(_get(c, "prKg"), lambda v: _num_in(v, 0, 1000))):
                raise self.fail(f"动作字段不完整或无效：{id}")
            if t == CategoryType.yoga:
                raise self.fail(f"瑜伽不用动作库（视频写在瑜伽 session 的 video 里）：{id}")
            video = None
            if _get(c, "video") is not None:
                holder = _decode(ExerciseCategory, {"id": id, "name": name, "type": t.value, "targetMuscle": [],
                                                    "video": _get(c, "video")})
                video = holder.video if holder else None
                if video is not None and video.type == "file":  # local upload is out of scope
                    video = None
            cue = _string(_get(c, "cue"))
            out.categories.append(ExerciseCategory(id=id, name=name, type=t, targetMuscle=list(tm), cue=cue or None,
                                                   video=video, prKg=_number(_get(c, "prKg"))))
        cat_type = {}
        for c in self.state.categories:
            cat_type.setdefault(c.id, c.type)
        for c in out.categories:
            cat_type[c.id] = c.type
        for x in self.arr(_get(lib, "exercises"), "exercises", 1000):
            id = self.uid(_get(x, "id"), "exercise")
            cat = _string(_get(x, "categoryId"))
            if not (_text_ok(_get(x, "name")) and cat is not None and cat in cat_type):
                raise self.fail(f"变体需 name，且 categoryId 必须是已有或文件内的动作：{id}")
            s = _get(x, "setting")
            ex = _decode(Exercise, x) if s is not None and _setting_ok(s) else None
            if ex is None:
                raise self.fail(f"变体设置无效：{id}")
            out.exercises.append(ex)
        exercise_ids = {e.id for e in self.state.exercises} | {e.id for e in out.exercises}
        for x in self.arr(_get(lib, "supersets"), "supersets", 200):
            id = self.uid(_get(x, "id"), "superset")
            rest = _number(_get(x, "restBetweenRoundsSec"))
            ids = _array(_get(x, "exerciseIds"))
            ok = (_text_ok(_get(x, "name")) and ids is not None and 2 <= len(ids) <= 6
                  and all(isinstance(i, str) and i in exercise_ids for i in ids) and _int_in(_get(x, "rounds"), 1, 20)
                  and _opt(_get(x, "restBetweenRoundsSec"), lambda v: _num_in(v, 0, 1800))
                  and _opt(_get(x, "restBetweenRoundsSecMin"), lambda v: _num_in(v, 0, rest if rest is not None else 1800)))
            ss = _decode(SupersetExercise, x) if ok else None
            if ss is None:
                raise self.fail(f"超级组无效或引用了不存在的变体：{id}")
            out.supersets.append(ss)
        for g in self.arr(_get(lib, "ingredients"), "ingredients", 500):
            id = self.uid(_get(g, "id"), "ingredient")
            m = _get(g, "macro")
            cat = _enum(IngredientCategory, _get(g, "category"))
            kind = _enum(UnitKind, _get(_get(g, "unit"), "kind"))
            if not (_text_ok(_get(g, "name")) and cat is not None and kind is not None and isinstance(m, dict)
                    and _num_in(m.get("kcal"), 0, 1000) and all(_num_in(m.get(k), 0, 100) for k in ("protein", "carb", "fat"))):
                raise self.fail(f"食材字段不完整或无效（单位只能是 per100g / piece / scoop）：{id}")
            label = _string(_get(_get(g, "unit"), "label"))
            if label != kind.label:
                raise self.fail(f"食材单位 label 只能是「100 g」「1 个」「1 scoop」：{id}（{label or ''}）")
            macro = Macro(kcal=_number(m["kcal"]), protein=_number(m["protein"]), carb=_number(m["carb"]), fat=_number(m["fat"]))
            if not kcal_matches(macro):
                calc = kcal(macro.protein, macro.carb, macro.fat)
                raise self.fail(f"食材热量与 P×4+C×4+F×9 不符：{id}（{plain(macro.kcal)} vs {int(swift_round(calc))}）")
            tags = None
            if _get(g, "macroTags") is not None:
                a = _array(_get(g, "macroTags"))
                parsed = [t for t in (_enum(MacroTag, v) for v in a or []) if t is not None]
                if a is None or len(parsed) != len(a):
                    raise self.fail(f"macroTags 无效：{id}")
                tags = parsed
            out.ingredients.append(Ingredient(id=id, name=g["name"], category=cat, unit=IngredientUnit(kind=kind, label=kind.label),
                                              macro=macro, macroTags=tags))
        return out

    # MARK: plan (Spec 导入 #2 #3 #8 #9)

    def plan(self, p: Any, out: ParsedImport) -> None:
        st, lib = self.state, out.library
        ss_exercises: dict[str, list[str]] = {}
        for s in st.supersets:
            ss_exercises.setdefault(s.id, s.exerciseIds)
        for s in lib.supersets:
            ss_exercises[s.id] = s.exerciseIds
        ex_category: dict[str, str] = {}
        for e in st.exercises:
            ex_category.setdefault(e.id, e.categoryId)
        for e in lib.exercises:
            ex_category[e.id] = e.categoryId
        cat_type: dict[str, CategoryType] = {}
        for c in st.categories:
            cat_type.setdefault(c.id, c.type)
        for c in lib.categories:
            cat_type[c.id] = c.type
        unit_kind: dict[str, UnitKind] = {}
        for g in st.ingredients:
            unit_kind.setdefault(g.id, g.unit.kind)
        for g in lib.ingredients:
            unit_kind[g.id] = g.unit.kind
        missing: list[str] = []

        def miss(r: str) -> None:
            if r not in missing:
                missing.append(r)
        blocked: list[str] = []  # ids of training already started / done in the App
        session_keys: set[str] = set()
        for x in self.arr(_get(p, "sessions"), "sessions", 500):
            id = self.uid(_get(x, "id"), "session")
            old = st.session(id)
            if old is not None and old.status != SessionStatus.planned:
                blocked.append(id)
            date = _string(_get(x, "date"))
            t = _enum(CategoryType, _get(x, "type"))
            if not (date is not None and dates.is_valid(date) and _int_in(_get(x, "order"), 0, 20) and t is not None):
                raise self.fail(f"session 需 date、order、type：{id}")
            order = _int(_get(x, "order"))
            if not (_planned_only(_get(x, "status")) and _get(x, "startedAt") is None and _get(x, "finishedAt") is None):
                raise self.fail(f"计划文件只能包含 planned 的 session：{id}")
            planned_min = _int(_get(x, "plannedMin"))
            if not (_str(_get(x, "title"), 40)
                    and _opt(_get(x, "plannedStart"), lambda v: isinstance(v, str) and _CLOCK.search(v) is not None)
                    and _opt(_get(x, "plannedMin"), lambda v: _int_in(v, 1, 600))
                    and _opt(_get(x, "plannedMinMax"), lambda v: _int_in(v, planned_min if planned_min is not None else 1, 600))):
                raise self.fail(f"session 的 title / plannedStart / plannedMin 无效：{id}")
            key = f"{date}#{order}"
            if key in session_keys:
                raise self.fail(f"同一天 session order 重复：{key}")
            session_keys.add(key)
            video = None
            v = _get(x, "video")
            if t == CategoryType.yoga and v is not None:  # optional (2026-11-29 A)
                url = _string(_get(v, "url"))
                if not (url is not None and youtube_video_id(url) is not None and _text_ok(_get(v, "title"))
                        and _int_in(_get(v, "durationMin"), 1, 600)):
                    raise self.fail(f"瑜伽 session 的 video 需：YouTube 链接、1–100 字的标题、1–600 分钟：{id}")
                video = SessionVideo(url=url, title=v["title"], durationMin=_int(v["durationMin"]))
            elif v is not None:
                raise self.fail(f"只有瑜伽 session 能写 video：{id}")
            out.sessions.append(TrainingSession(
                id=id, date=date, order=order, type=t, title=_string(_get(x, "title")), plannedStart=_string(_get(x, "plannedStart")),
                plannedMin=planned_min if planned_min is not None else (video.durationMin if video else None),
                plannedMinMax=_int(_get(x, "plannedMinMax")), video=video))
        session_type: dict[str, CategoryType] = {}
        for s in out.sessions:
            session_type.setdefault(s.id, s.type)
        workout_keys: set[str] = set()
        for w in self.arr(_get(p, "workouts"), "workouts", 3000):
            id = self.uid(_get(w, "id"), "workout")
            old_w = next((x for x in st.workouts if x.id == id), None)
            if old_w is not None:
                os_ = st.session(old_w.sessionId)
                if os_ is not None and os_.status != SessionStatus.planned:
                    blocked.append(id)
            sid = _string(_get(w, "sessionId"))
            s_type = session_type.get(sid) if sid is not None else None
            if s_type is None or not _int_in(_get(w, "order"), 0, 50):
                raise self.fail(f"workout 需属于文件内的 session，并有 order：{id}")
            order = _int(_get(w, "order"))
            if s_type == CategoryType.yoga:
                raise self.fail(f"瑜伽 session 不能有 workout（视频写在 session 上）：{id}")
            if not (_planned_only(_get(w, "status")) and _get(w, "actual") is None):
                raise self.fail(f"计划文件只能包含 planned 的 workout：{id}")
            ex_id, ss_id = _string(_get(w, "exerciseId")), _string(_get(w, "supersetExerciseId"))
            if (ex_id is None) == (ss_id is None):
                raise self.fail(f"workout 需 exerciseId 或 supersetExerciseId 之一：{id}")
            refs = [ex_id] if ex_id is not None else ss_exercises.get(ss_id)
            if refs is None:
                miss(f"superset:{ss_id}")
                continue
            for r in refs:
                if r not in ex_category:
                    miss(f"exercise:{r}")
            if all(r in ex_category for r in refs) and any(cat_type.get(ex_category[r]) != s_type for r in refs):
                raise self.fail(f"workout 的动作类型与 session 类型不一致：{id}")
            key = f"{sid}#{order}"
            if key in workout_keys:
                raise self.fail(f"同一 session 内 order 重复：{key}")
            workout_keys.add(key)
            out.workouts.append(Workout(id=id, sessionId=sid, order=order, exerciseId=ex_id, supersetExerciseId=ss_id))
        # A run is one plan (one run variant) on one timer.
        for x in out.sessions:
            if x.type == CategoryType.run:
                ws = [w for w in out.workouts if w.sessionId == x.id]
                if len(ws) != 1 or ws[0].exerciseId is None:
                    raise self.fail(f"跑步 session 需要正好 1 个跑步计划：{x.id}")
        if blocked:
            raise ImportError("与 App 内已开始 / 已完成的训练 id 重复：" + "、".join(blocked), ids=blocked)
        # 餐次 (2026-11-28): a meal uses an App 餐次 id, or one listed in the file's `mealTypes` with its name. A new
        # one whose name matches an App 餐次 is filed under that one; otherwise it is created as a custom 餐次.
        app_types = st.meal_type_list
        file_names: dict[str, str] = {}
        for t in self.arr(_get(p, "mealTypes"), "mealTypes", 50):
            tid = _string(_get(t, "id"))
            raw_name = _string(_get(t, "name"))
            name = trim(raw_name) if raw_name is not None else None
            if not (tid is not None and meal_type_id_ok(tid) and name is not None and 1 <= count(name) <= 12):
                raise self.fail(f"mealTypes 需 id（字母、数字、_ 或 -，最多 40 个）和 1–12 字的名称：{tid or ''}")
            file_names[tid] = name

        def session_of(raw: str) -> str:
            if any(t.id == raw for t in app_types):
                return raw
            name = file_names.get(raw)
            if name is None:
                raise self.fail(f"未知餐次：{raw}（App 没有，需在 mealTypes 里写名称）")
            same = next((t for t in app_types if t.name.lower() == name.lower()), None)
            if same is not None:
                return same.id
            if not any(t.id == raw for t in out.mealTypes):
                out.mealTypes.append(MealType(id=raw, name=name, order=len(app_types) + len(out.mealTypes), hidden=False))
            return raw
        meal_keys: set[str] = set()
        for m in self.arr(_get(p, "meals"), "meals", 1000):
            date, raw = _string(_get(m, "date")), _string(_get(m, "mealSession"))
            if not (date is not None and dates.is_valid(date) and raw is not None):
                raise self.fail(f"meal 需 date 和 mealSession：{_string(_get(m, 'id')) or ''}")
            session = session_of(raw)
            key = meal_id(date, session)
            if not (_planned_only(_get(m, "status")) and _get(m, "logged") is None):
                raise self.fail(f"计划文件只能包含 planned 的餐：{key}")
            if key in meal_keys:
                raise self.fail(f"同一天同一餐重复：{key}")
            meal_keys.add(key)
            items = _array(_get(m, "items"))
            if items is None or not 1 <= len(items) <= 40 or not _str(_get(m, "note"), 40):
                raise self.fail(f"meal 需 1–40 个食材：{key}")
            portions: list[PortionItem] = []
            for x in items:
                ing = _string(_get(x, "ingredientId"))
                kind = unit_kind.get(ing) if ing is not None else None
                if kind is None:
                    miss(f"ingredient:{ing or ''}")
                    continue
                q = _get(x, "qty")
                n = _number(q)
                if not (q is None or (n is not None and qty_valid(n, kind))):
                    raise self.fail(f"数量无效（g 需大于 0，个 需整数，scoop 需 0.5 的倍数）：{key} · {ing}")
                portions.append(PortionItem(ingredientId=ing, qty=n))
            out.meals.append(Meal(id=key, date=date, mealSession=session, items=portions, note=_string(_get(m, "note"))))
        if missing:
            shown = "、".join(missing[:8]) + (f" 等 {len(missing)} 个" if len(missing) > 8 else "")
            raise ImportError("引用了 App 和文件里都没有的条目：" + shown, missing=missing)

        def macro_ok(m: Any) -> Macro | None:
            if not (m is not None and _num_in(_get(m, "kcal"), 0, 10000)
                    and all(_num_in(_get(m, k), 0, 1500) for k in ("protein", "carb", "fat"))):
                return None
            return Macro(kcal=_number(m["kcal"]), protein=_number(m["protein"]), carb=_number(m["carb"]), fat=_number(m["fat"]))
        target_dates: set[str] = set()
        for x in self.arr(_get(p, "dailyMacroTargets"), "dailyMacroTargets", 400):
            date = _string(_get(x, "date"))
            ok = date is not None and dates.is_valid(date) and date not in target_dates
            if ok:
                target_dates.add(date)
            macro = macro_ok(_get(x, "macro")) if ok else None
            if macro is None or not _str(_get(x, "note")):
                raise self.fail(f"每日 macro 设定无效：{date or ''}")
            out.dailyTargets.append(DailyMacroTarget(date=date, macro=macro, note=_string(_get(x, "note"))))
        t = _get(p, "macroTarget")
        if t is not None:
            macro = macro_ok(_get(t, "macro"))
            if macro is None:
                raise self.fail("macroTarget 无效")
            out.macroTarget = MacroTarget(macro=macro)


def parse(data: bytes, state: HealthState) -> ParsedImport:
    """Validates a prp_library / prp_plan file against the current App state. Raises `ImportError`."""
    return _Validator(state).parse(data)


# MARK: preview and changes

@dataclass
class ImportOptions:
    overwriteLibrary: bool = False  # 「用文件内容覆盖」 same id, different content (default: keep the App's)
    replaceMacroTarget: bool = False  # 「替换 App 的总设定」; ignored when the App has none yet (the file's is used)


@dataclass
class DiffList(Generic[T]):
    added: list[T] = field(default_factory=list)
    conflicts: list[T] = field(default_factory=list)


@dataclass
class LibraryDiff:
    categories: DiffList[ExerciseCategory] = field(default_factory=DiffList)
    exercises: DiffList[Exercise] = field(default_factory=DiffList)
    supersets: DiffList[SupersetExercise] = field(default_factory=DiffList)
    ingredients: DiffList[Ingredient] = field(default_factory=DiffList)

    def _all(self) -> list[DiffList[Any]]:
        return [self.categories, self.exercises, self.supersets, self.ingredients]

    @property
    def added_count(self) -> int:
        return sum(len(d.added) for d in self._all())

    @property
    def conflict_count(self) -> int:
        return sum(len(d.conflicts) for d in self._all())

    @property
    def conflict_names(self) -> list[str]:
        return [x.name for d in self._all() for x in d.conflicts]


@dataclass
class MacroTargetChange:
    app: Macro | None
    file: Macro
    applies: bool


@dataclass
class ManualEditWarning:
    """手动修改 in the dates an import will overwrite (mock v3 §5): shown as a warning; the import still overwrites them."""
    days: list[str]
    sessions: int  # hand-made / edited planned sessions that will be replaced
    dietDays: int  # days whose meals were changed by hand

    @property
    def text(self) -> str:
        parts = ([f"训练 {self.sessions} 次"] if self.sessions > 0 else []) + ([f"整天饮食 {self.dietDays} 天"] if self.dietDays > 0 else [])
        return f"⚠ {'、'.join(dates.short(d) for d in self.days)} 有手动修改的安排（{'、'.join(parts)}），导入会和其他日期一样被覆盖。"


@dataclass
class ImportPreview:
    """What the import page shows before 「确认导入」 (Spec 导入 #6)."""
    type: HealthFileType
    options: ImportOptions
    diff: LibraryDiff
    sessions: list[TrainingSession] = field(default_factory=list)
    workouts: list[Workout] = field(default_factory=list)
    meals: list[Meal] = field(default_factory=list)  # to be written (slots already logged in the App are kept)
    dailyTargets: list[DailyMacroTarget] = field(default_factory=list)
    days: list[str] = field(default_factory=list)  # dates the file covers after the range filter
    ignoredCount: int = 0  # entries before today or outside the chosen range
    replacedDays: list[str] = field(default_factory=list)  # dates whose planned things in the App will be replaced
    macroTarget: MacroTargetChange | None = None
    newMealTypes: list[MealType] = field(default_factory=list)
    manualEdits: ManualEditWarning | None = None

    @property
    def total(self) -> int:
        return (len(self.sessions) + len(self.meals) + len(self.dailyTargets) + self.diff.added_count
                + (self.diff.conflict_count if self.options.overwriteLibrary else 0)
                + (1 if self.macroTarget is not None and self.macroTarget.applies else 0))

    @property
    def is_empty(self) -> bool:
        """「没有需要导入的内容」: the Import button is disabled."""
        return self.total == 0


def preview_json(p: ImportPreview) -> dict[str, Any]:
    """The preview as JSON for the API (records as the App writes them)."""
    def ids(d: DiffList[Any]) -> dict[str, list[str]]:
        return {"added": [x.id for x in d.added], "addedNames": [x.name for x in d.added], "conflicts": [x.id for x in d.conflicts]}
    m, w = p.macroTarget, p.manualEdits
    return {"type": p.type.value,
            "diff": {"categories": ids(p.diff.categories), "exercises": ids(p.diff.exercises), "supersets": ids(p.diff.supersets),
                     "ingredients": ids(p.diff.ingredients), "conflictNames": p.diff.conflict_names,
                     "addedCount": p.diff.added_count, "conflictCount": p.diff.conflict_count},
            "sessions": [x.dump() for x in p.sessions], "workouts": [x.dump() for x in p.workouts], "meals": [x.dump() for x in p.meals],
            "dailyTargets": [x.dump() for x in p.dailyTargets], "days": p.days, "ignoredCount": p.ignoredCount,
            "replacedDays": p.replacedDays,
            "macroTarget": None if m is None else {"app": m.app.dump() if m.app else None, "file": m.file.dump(), "applies": m.applies},
            "newMealTypes": [x.dump() for x in p.newMealTypes],
            "manualEdits": None if w is None else {"days": w.days, "sessions": w.sessions, "dietDays": w.dietDays, "text": w.text},
            "total": p.total, "isEmpty": p.is_empty}


def default_range(today: str) -> DateRange:
    """Default range on the import page: next Monday – Sunday."""
    mon = dates.next_monday(today)
    return DateRange(mon, dates.adding(6, mon))


def import_range(preset: str, today: str) -> DateRange:
    match preset:
        case "nextWeek": return default_range(today)
        case "next7": return DateRange(today, dates.adding(6, today))
        case "next14": return DateRange(today, dates.adding(13, today))
        case "next30": return DateRange(today, dates.adding(29, today))
        case _: return DateRange()


def library_diff(lib: LibraryBundle, state: HealthState) -> LibraryDiff:
    """Answer 2: prKg and video are not compared (same as the mock)."""
    def diff(items: list[Any], current: Callable[[str], Any], same: Callable[[Any, Any], bool]) -> DiffList[Any]:
        d: DiffList[Any] = DiffList()
        for o in items:
            old = current(o.id)
            if old is None:
                d.added.append(o)
            elif not same(o, old):
                d.conflicts.append(o)
        return d
    eq = lambda a, b: a == b  # noqa: E731
    return LibraryDiff(
        categories=diff(lib.categories, state.category, lambda a, b: a.name == b.name and a.type == b.type
                        and a.targetMuscle == b.targetMuscle and (a.cue or "") == (b.cue or "")),
        exercises=diff(lib.exercises, state.exercise, eq), supersets=diff(lib.supersets, state.superset, eq),
        ingredients=diff(lib.ingredients, state.ingredient, eq))


def _dropped_sessions(days: set[str], file_session_ids: set[str], state: HealthState) -> list[TrainingSession]:
    """Planned sessions on the file's dates, plus planned sessions the file re-dates by id."""
    return [s for s in state.sessions if s.status == SessionStatus.planned and (s.date in days or s.id in file_session_ids)]


def preview(parsed: ParsedImport, state: HealthState, today: str, range: DateRange, options: ImportOptions) -> ImportPreview:
    p = ImportPreview(type=parsed.type, options=options, diff=library_diff(parsed.library, state))
    if parsed.type != HealthFileType.plan:
        return p
    keep = lambda d: d >= today and range.contains(d)  # noqa: E731
    p.sessions = [s for s in parsed.sessions if keep(s.date)]
    session_ids = {s.id for s in p.sessions}
    p.workouts = [w for w in parsed.workouts if w.sessionId in session_ids]
    meals_in_range = [m for m in parsed.meals if keep(m.date)]
    logged = {m.id for m in state.meals if m.is_logged}
    p.meals = [m for m in meals_in_range if m.id not in logged]
    p.dailyTargets = [t for t in parsed.dailyTargets if keep(t.date)]
    used = {m.mealSession for m in p.meals}
    p.newMealTypes = [t for t in parsed.mealTypes if t.id in used]
    p.days = sorted({s.date for s in p.sessions} | {m.date for m in meals_in_range} | {t.date for t in p.dailyTargets})
    p.ignoredCount = (len(parsed.sessions) - len(p.sessions) + len(parsed.meals) - len(meals_in_range)
                      + len(parsed.dailyTargets) - len(p.dailyTargets))
    p.replacedDays = [d for d in p.days if any(s.date == d and s.status == SessionStatus.planned for s in state.sessions)
                      or any(m.date == d and not m.is_logged for m in state.meals) or any(t.date == d for t in state.dayTargets)]
    days = set(p.days)
    edited = [s for s in _dropped_sessions(days, session_ids, state) if s.editedManually is True]
    diet_days = state.manualDietDays & days
    if edited or diet_days:
        p.manualEdits = ManualEditWarning(days=sorted({s.date for s in edited} | diet_days), sessions=len(edited), dietDays=len(diet_days))
    if parsed.macroTarget is not None:
        app = state.macroTarget.macro if state.macroTarget else None
        f = parsed.macroTarget.macro
        p.macroTarget = MacroTargetChange(app=app, file=f, applies=(app is None or options.replaceMacroTarget) and app != f)
    return p


def _numbered(types: list[MealType]) -> list[MealType]:
    return [MealType(id=t.id, name=t.name, order=i, hidden=t.is_hidden, builtIn=True if t.is_built_in else None)
            for i, t in enumerate(types)]


def changes(p: ImportPreview, state: HealthState) -> HealthChanges:
    """The writes for 「确认导入」 (Spec 导入 #5 #7 #9 + answers 3 / 4 / 6)."""
    c = HealthChanges()
    ow = p.options.overwriteLibrary

    def keep_extras(f: ExerciseCategory) -> ExerciseCategory:
        old = state.category(f.id)
        return f.model_copy(update={"video": f.video if f.video is not None else (old.video if old else None),
                                    "prKg": f.prKg if f.prKg is not None else (old.prKg if old else None)})
    d = p.diff
    c.categories = d.categories.added + ([keep_extras(x) for x in d.categories.conflicts] if ow else [])
    c.exercises = d.exercises.added + (d.exercises.conflicts if ow else [])
    c.supersets = d.supersets.added + (d.supersets.conflicts if ow else [])
    c.ingredients = d.ingredients.added + (d.ingredients.conflicts if ow else [])
    if p.type != HealthFileType.plan:
        return c
    days = set(p.days)
    file_session_ids, file_workout_ids = {s.id for s in p.sessions}, {w.id for w in p.workouts}
    dropped = {s.id for s in _dropped_sessions(days, file_session_ids, state)}
    c.deleteSessionIds = dropped
    c.deleteWorkoutIds = {w.id for w in state.workouts if w.sessionId in dropped or w.id in file_workout_ids}
    taken = {f"{s.date}#{s.order}" for s in state.sessions if s.id not in dropped}
    for s in sorted(p.sessions, key=lambda s: (s.date, s.order)):
        order = s.order
        while f"{s.date}#{order}" in taken:  # kept training holds this slot
            order += 1
        taken.add(f"{s.date}#{order}")
        c.sessions.append(s if order == s.order else s.model_copy(update={"order": order}))
    c.workouts = list(p.workouts)
    c.deleteMealIds = {m.id for m in state.meals if m.date in days and not m.is_logged}
    c.meals = list(p.meals)
    c.deleteDayTargetDates = {t.date for t in state.dayTargets if t.date in days}
    c.clearManualDietDays = state.manualDietDays & days  # the day now is the file's
    c.dayTargets = list(p.dailyTargets)
    if p.macroTarget is not None and p.macroTarget.applies:
        c.macroTarget = MacroTarget(macro=p.macroTarget.file)
    if p.newMealTypes:
        c.mealTypes = _numbered(state.meal_type_list + [t for t in p.newMealTypes if state.meal_type(t.id) is None])
    return c


def seed(library: bytes, plan: bytes, today: str) -> HealthChanges:
    """First launch: write PRP_library.json, then PRP_plan_week1.json, through the same rules
    (all dates from today on; the App has no total target yet, so the file's is used)."""
    state = HealthState()
    lib = changes(preview(parse(library, state), state, today, DateRange(), ImportOptions()), state)
    state.apply(lib)
    c = changes(preview(parse(plan, state), state, today, DateRange(), ImportOptions()), state)
    c.categories = lib.categories + c.categories
    c.exercises = lib.exercises + c.exercises
    c.supersets = lib.supersets + c.supersets
    c.ingredients = lib.ingredients + c.ingredients
    return c


# MARK: export (prp_records schemaVersion 5, Spec「导出」)

def export_range(preset: str, today: str) -> DateRange:
    """Export page date choices: last7, last30, week (本周计划), all."""
    match preset:
        case "last7": return DateRange(dates.adding(-6, today), today)
        case "last30": return DateRange(dates.adding(-29, today), today)
        case "week": return DateRange(today, dates.adding(6, today))
        case _: return DateRange()


def _round1(m: Macro) -> Macro:
    r = lambda v: swift_round(v * 10) / 10  # noqa: E731
    return Macro(kcal=r(m.kcal), protein=r(m.protein), carb=r(m.carb), fat=r(m.fat))


def records(s: HealthState, r: DateRange, exported_at: str) -> dict[str, Any]:
    """The prp_records file as JSON (keys as Swift writes them)."""
    sessions = sorted((x for x in s.sessions if r.contains(x.date)), key=lambda x: (x.date, x.order))
    ids = {x.id for x in sessions}
    workouts = sorted((w for w in s.workouts if w.sessionId in ids), key=lambda w: (w.sessionId, w.order))
    meals = sorted((m for m in s.meals if r.contains(m.date)), key=lambda m: (m.date, s.meal_order(m.mealSession)))

    def meal_record(m: Meal) -> dict[str, Any]:
        j: dict[str, Any] = {"id": m.id, "date": m.date, "mealSession": m.mealSession,
                             "status": (MealStatus.logged if m.is_logged else MealStatus.planned).value,
                             "items": [i.dump() for i in m.items], "plannedMacro": _round1(macro_of(m.items, s)).dump()}
        if m.skipped is True:
            j["skipped"] = True
        if m.note is not None:
            j["note"] = m.note
        if m.logged is not None:
            j["logged"] = {"items": [i.dump() for i in m.logged.items], "macro": _round1(m.logged.macro).dump(),
                           "loggedAt": m.logged.loggedAt}
        return j
    ex_ids: set[str] = set()
    ss_ids: set[str] = set()
    ing_ids: set[str] = set()
    for w in workouts:
        if w.exerciseId is not None:
            ex_ids.add(w.exerciseId)
        if w.supersetExerciseId is not None:
            ss_ids.add(w.supersetExerciseId)
            ss = s.superset(w.supersetExerciseId)
            ex_ids.update(ss.exerciseIds if ss else [])
        for a in w.actual or []:
            ex_ids.add(a.exerciseId)
    for m in meals:
        for i in m.items + (m.logged.items if m.logged else []):
            ing_ids.add(i.ingredientId)
    exercises = [e for e in s.exercises if e.id in ex_ids]
    cat_ids = {e.categoryId for e in exercises}
    return {
        "schemaVersion": SCHEMA_VERSION, "type": "prp_records", "exportedAt": exported_at,
        "period": {"from": r.start, "to": r.end},
        "sessions": [x.dump() for x in sessions], "workouts": [w.dump() for w in workouts],
        "meals": [meal_record(m) for m in meals],
        "weights": [w.dump() for w in sorted((w for w in s.weights if r.contains(w.date)), key=lambda w: w.date)],
        "macroTargets": {"default": s.macroTarget.macro.dump() if s.macroTarget else None,
                         "daily": [t.dump() for t in sorted((t for t in s.dayTargets if r.contains(t.date)), key=lambda t: t.date)]},
        "mealTypes": [t.dump() for t in _numbered(s.meal_type_list)],  # display order, hidden ones included
        "refs": {"categories": [c.model_copy(update={"video": None}).dump() for c in s.categories if c.id in cat_ids],
                 "exercises": [e.dump() for e in exercises],
                 "supersets": [x.dump() for x in s.supersets if x.id in ss_ids],
                 "ingredients": [g.dump() for g in s.ingredients if g.id in ing_ids]},
    }


def file_name(r: DateRange) -> str:
    """「PRP_health_<from>_<to>.json」"""
    return f"PRP_health_{r.start or 'all'}_{r.end or 'all'}.json"


def summary(f: dict[str, Any]) -> list[tuple[str, str]]:
    """Export page preview rows."""
    ss, ws, ms, refs = f["sessions"], f["workouts"], f["meals"], f["refs"]
    n = lambda xs, k, v: sum(1 for x in xs if x.get(k) == v)  # noqa: E731
    return [("训练 Session", f"{len(ss)} 次 · done {n(ss, 'status', 'done')} · planned {n(ss, 'status', 'planned')}"),
            ("Workout", f"{len(ws)} 项 · done {n(ws, 'status', 'done')} · skipped {n(ws, 'status', 'skipped')}"),
            ("餐食", f"{len(ms)} 餐 · logged {n(ms, 'status', 'logged')} · planned {n(ms, 'status', 'planned')}"),
            ("体重", f"{len(f['weights'])} 条"),
            ("引用的动作 / 食材", f"{len(refs['categories'])} 动作 · {len(refs['exercises'])} 变体 · {len(refs['ingredients'])} 食材")]
