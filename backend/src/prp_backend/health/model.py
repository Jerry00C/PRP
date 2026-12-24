"""Health data model: the same JSON as Packages/PRPHealth/Sources/HealthModel (Swift).

The rows in Supabase `items` hold the JSON the Swift App wrote, and both sides must read each other's. Swift leaves
out nil fields, so `dump()` leaves out None; the exceptions are `PortionItem.qty` (an explicit null means 适量) and
None inside lists (`MacroWeekTemplate.days`).
"""
from __future__ import annotations

import re
from enum import Enum
from typing import Annotated, Any, Literal, Union

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_serializer, model_validator


class Model(BaseModel):
    model_config = ConfigDict(extra="ignore", use_enum_values=False, validate_assignment=False)

    def dump(self) -> dict[str, Any]:
        """JSON-ready dict, nil fields left out (as Swift's JSONEncoder does)."""
        return self.model_dump(mode="json", exclude_none=True)


# MARK: train


class CategoryType(str, Enum):
    weight = "weight"
    yoga = "yoga"
    run = "run"


_HTTP = re.compile(r"^https?://\S+$", re.IGNORECASE)
_YT = [re.compile(r"youtu\.be/([A-Za-z0-9_-]{11})"), re.compile(r"[?&]v=([A-Za-z0-9_-]{11})"),
       re.compile(r"youtube\.com/(?:shorts|embed|live)/([A-Za-z0-9_-]{11})")]


def is_http_url(s: str) -> bool:
    return _HTTP.match(s) is not None


def youtube_video_id(url: str) -> str | None:
    """The 11-character id from youtube.com/watch?v=, youtu.be/, /shorts/, /embed/, /live/ links."""
    if not is_http_url(url):
        return None
    for p in _YT:
        m = p.search(url)
        if m:
            return m.group(1)
    return None


class YouTubeVideo(Model):
    type: Literal["youtube"] = "youtube"
    videoId: str
    url: str

    @model_validator(mode="before")
    @classmethod
    def _fill_id(cls, v: Any) -> Any:
        if isinstance(v, dict) and not v.get("videoId"):
            vid = youtube_video_id(v.get("url", ""))
            if vid is None:
                raise ValueError("not a YouTube url")
            v = {**v, "videoId": vid}
        return v


class UrlVideo(Model):
    type: Literal["url"] = "url"
    url: str

    @field_validator("url")
    @classmethod
    def _http(cls, v: str) -> str:
        if not is_http_url(v):
            raise ValueError("not an http(s) url")
        return v


class FileVideo(Model):
    type: Literal["file"] = "file"
    storageKey: str
    fileName: str
    bytes: int


Video = Annotated[Union[YouTubeVideo, UrlVideo, FileVideo], Field(discriminator="type")]


class ExerciseCategory(Model):
    id: str
    name: str
    type: CategoryType
    targetMuscle: list[str]
    cue: str | None = None
    video: Video | None = None
    prKg: float | None = None


class SetsRepsSetting(Model):
    type: Literal["setsReps"] = "setsReps"
    sets: int
    reps: int
    repsMax: int | None = None
    perSide: bool | None = None
    weightKg: float
    bodyweight: bool | None = None
    rir: int | None = None
    rirMin: int | None = None
    restSec: float
    isPrTest: bool | None = None


class TimedSet(Model):
    seconds: float


class TimedSetting(Model):
    type: Literal["timed"] = "timed"
    sets: list[TimedSet]
    secondsMin: float | None = None
    perSide: bool | None = None
    restSec: float | None = None


class RunSegment(Model):
    """One treadmill segment: minutes, target speed (km/h, 1–25, None = 速度待定) and incline (%, 0–15)."""
    name: str
    minutes: float
    minutesMax: float | None = None
    speedKmh: float | None = None
    inclinePct: float | None = None
    note: str | None = None


class RunSetting(Model):
    type: Literal["run"] = "run"
    segments: list[RunSegment]


Setting = Annotated[Union[SetsRepsSetting, TimedSetting, RunSetting], Field(discriminator="type")]


class Exercise(Model):
    id: str
    categoryId: str
    name: str
    setting: Setting


class SupersetExercise(Model):
    id: str
    name: str
    exerciseIds: list[str]
    rounds: int
    restBetweenRoundsSec: float | None = None
    restBetweenRoundsSecMin: float | None = None


class SessionStatus(str, Enum):
    planned = "planned"
    inProgress = "inProgress"
    done = "done"


class Feel(str, Enum):
    easy = "easy"
    steady = "steady"
    hard = "hard"


class SessionVideo(Model):
    url: str
    title: str
    durationMin: int


class TrainingSession(Model):
    """Stored flat; `video` / `completed` / `note` are set only for yoga (enforced by the rules)."""
    id: str
    date: str
    order: int
    type: CategoryType
    title: str | None = None
    plannedStart: str | None = None
    plannedMin: int | None = None
    plannedMinMax: int | None = None
    status: SessionStatus = SessionStatus.planned
    startedAt: str | None = None
    finishedAt: str | None = None
    activeSec: float | None = None
    feel: Feel | None = None
    editedManually: bool | None = None
    video: SessionVideo | None = None
    completed: bool | None = None
    note: str | None = None


class WorkoutStatus(str, Enum):
    planned = "planned"
    done = "done"
    skipped = "skipped"


class ActualSet(Model):
    setIndex: int
    weightKg: float
    reps: int
    rir: int | None = None
    restSec: float


class ActualTimedSet(Model):
    setIndex: int
    seconds: float


class SpeedEntry(Model):
    atSec: float
    speedKmh: float
    inclinePct: float | None = None
    fromSec: float | None = None
    toSec: float | None = None


class HeartEntry(Model):
    atSec: float
    bpm: int
    fromSec: float | None = None
    toSec: float | None = None


class SetsRepsRecord(Model):
    type: Literal["setsReps"] = "setsReps"
    exerciseId: str
    sets: list[ActualSet]


class TimedRecord(Model):
    type: Literal["timed"] = "timed"
    exerciseId: str
    sets: list[ActualTimedSet]


class RunRecord(Model):
    """The run timer's total, the distance typed at the end, and the two logs in time order (always written)."""
    type: Literal["run"] = "run"
    exerciseId: str
    durationSec: float
    distanceKm: float | None = None
    speedLog: list[SpeedEntry] = []
    heartLog: list[HeartEntry] = []


ActualRecord = Annotated[Union[SetsRepsRecord, TimedRecord, RunRecord], Field(discriminator="type")]


class Workout(Model):
    id: str
    sessionId: str
    order: int
    exerciseId: str | None = None
    supersetExerciseId: str | None = None
    status: WorkoutStatus = WorkoutStatus.planned
    skipReason: str | None = None
    actual: list[ActualRecord] | None = None


class RunDisplayUnit(str, Enum):
    kmh = "km/h"
    mph = "mph"


class WeightUnit(str, Enum):
    kg = "kg"
    lb = "lb"


# MARK: diet

BUILT_IN_MEALS = ["wakeup", "breakfast", "lunch", "preWorkout", "postWorkout", "dinner"]
_DEFAULT_MEAL_NAMES = {"wakeup": "Wake-up meal", "breakfast": "Breakfast", "lunch": "Lunch",
                       "preWorkout": "Pre-workout meal", "postWorkout": "Post-workout meal", "dinner": "Dinner"}


def default_meal_name(session: str) -> str | None:
    return _DEFAULT_MEAL_NAMES.get(session)


class MealType(Model):
    """餐次. Built-in ones can be renamed, hidden and moved but not deleted; custom ids are `mt_<n>`."""
    id: str
    name: str
    order: int
    hidden: bool | None = None
    builtIn: bool | None = None

    @property
    def is_hidden(self) -> bool:
        return self.hidden is True

    @property
    def is_built_in(self) -> bool:
        return self.id in BUILT_IN_MEALS


DEFAULT_MEAL_TYPES = [MealType(id=s, name=_DEFAULT_MEAL_NAMES[s], order=i, hidden=False, builtIn=True)
                      for i, s in enumerate(BUILT_IN_MEALS)]


class Macro(Model):
    kcal: float
    protein: float
    carb: float
    fat: float


MACRO_ZERO = Macro(kcal=0, protein=0, carb=0, fat=0)


class IngredientCategory(str, Enum):
    food = "food"
    supplement = "supplement"


class UnitKind(str, Enum):
    per100g = "per100g"
    piece = "piece"
    scoop = "scoop"

    @property
    def label(self) -> str:
        return {"per100g": "100 g", "piece": "1 个", "scoop": "1 scoop"}[self.value]


class IngredientUnit(Model):
    kind: UnitKind
    label: str


class MacroTag(str, Enum):
    protein = "protein"
    carb = "carb"
    fat = "fat"


class Ingredient(Model):
    id: str
    name: str
    category: IngredientCategory
    unit: IngredientUnit
    macro: Macro  # per unit (100 g / 1 个 / 1 scoop)
    macroTags: list[MacroTag] | None = None  # None / empty = derive from calorie share

    @field_validator("macroTags")
    @classmethod
    def _empty_is_none(cls, v: list[MacroTag] | None) -> list[MacroTag] | None:
        return v or None


class PortionItem(Model):
    ingredientId: str
    qty: float | None  # None = 适量 (no macro); always written, as an explicit null

    @model_serializer(mode="wrap")
    def _keep_null_qty(self, handler: Any) -> dict[str, Any]:
        d = handler(self)
        d.setdefault("qty", None)
        return d


class MealStatus(str, Enum):
    planned = "planned"
    logged = "logged"


class LoggedMeal(Model):
    items: list[PortionItem]
    macro: Macro
    loggedAt: str


def meal_id(date: str, session: str) -> str:
    return f"{date}:{session}"


class Meal(Model):
    id: str  # "<date>:<mealSession>"
    date: str
    mealSession: str
    status: MealStatus = MealStatus.planned
    items: list[PortionItem]
    note: str | None = None
    skipped: bool | None = None
    logged: LoggedMeal | None = None

    @model_validator(mode="before")
    @classmethod
    def _id(cls, v: Any) -> Any:
        if isinstance(v, dict) and "id" not in v and "date" in v and "mealSession" in v:
            v = {**v, "id": meal_id(v["date"], v["mealSession"])}
        return v

    @property
    def is_logged(self) -> bool:
        return self.status == MealStatus.logged or self.logged is not None


class MacroTarget(Model):
    macro: Macro


class DailyMacroTarget(Model):
    date: str
    macro: Macro
    note: str | None = None


class WeightEntry(Model):
    date: str
    kg: float


# MARK: templates (保存的计划)


class TemplateItem(Model):
    exerciseId: str | None = None
    supersetId: str | None = None


class SessionTemplate(Model):
    id: str
    name: str
    type: CategoryType
    title: str | None = None
    plannedStart: str | None = None
    plannedMin: int | None = None
    video: SessionVideo | None = None
    items: list[TemplateItem]
    createdAt: str
    uses: int = 0


class DayMeals(Model):
    mealSession: str
    items: list[PortionItem]
    note: str | None = None


class MealTemplate(Model):
    id: str
    name: str
    items: list[PortionItem]
    createdAt: str
    uses: int = 0


class DayTemplate(Model):
    id: str
    name: str
    meals: list[DayMeals]
    createdAt: str
    uses: int = 0


class WeekTemplate(Model):
    """Monday … Sunday."""
    id: str
    name: str
    days: list[list[DayMeals]]
    createdAt: str
    uses: int = 0


class MacroWeekTemplate(Model):
    """Monday … Sunday; None = the day uses the total target."""
    id: str
    name: str
    days: list[Macro | None]
    createdAt: str
    uses: int = 0
