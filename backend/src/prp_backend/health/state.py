"""HealthState and HealthChanges: Packages/PRPHealth/Sources/HealthModel/HealthState.swift.

Rules read a state and return a change set; the store applies the change set (deletes first, then upserts).
"""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import TypeVar

from prp_backend.health.model import (
    DEFAULT_MEAL_TYPES, DailyMacroTarget, DayTemplate, Exercise, ExerciseCategory, Ingredient, MacroTarget,
    MacroWeekTemplate, Meal, MealTemplate, MealType, SessionTemplate, SupersetExercise, TrainingSession, WeekTemplate,
    WeightEntry, Workout, default_meal_name,
)

T = TypeVar("T")


@dataclass
class HealthState:
    """The stored Health data (everything except the in-progress training and display settings)."""
    categories: list[ExerciseCategory] = field(default_factory=list)
    exercises: list[Exercise] = field(default_factory=list)
    supersets: list[SupersetExercise] = field(default_factory=list)
    ingredients: list[Ingredient] = field(default_factory=list)
    sessions: list[TrainingSession] = field(default_factory=list)
    workouts: list[Workout] = field(default_factory=list)
    meals: list[Meal] = field(default_factory=list)
    dayTargets: list[DailyMacroTarget] = field(default_factory=list)
    macroTarget: MacroTarget | None = None
    weights: list[WeightEntry] = field(default_factory=list)
    mealTypes: list[MealType] = field(default_factory=list)  # as stored; empty = never changed
    manualDietDays: set[str] = field(default_factory=set)
    sessionTemplates: list[SessionTemplate] = field(default_factory=list)  # newest first
    mealTemplates: list[MealTemplate] = field(default_factory=list)
    dayTemplates: list[DayTemplate] = field(default_factory=list)
    weekTemplates: list[WeekTemplate] = field(default_factory=list)
    macroWeekTemplates: list[MacroWeekTemplate] = field(default_factory=list)

    # MARK: lookups

    def category(self, id: str) -> ExerciseCategory | None:
        return next((x for x in self.categories if x.id == id), None)

    def exercise(self, id: str) -> Exercise | None:
        return next((x for x in self.exercises if x.id == id), None)

    def superset(self, id: str) -> SupersetExercise | None:
        return next((x for x in self.supersets if x.id == id), None)

    def ingredient(self, id: str) -> Ingredient | None:
        return next((x for x in self.ingredients if x.id == id), None)

    def session(self, id: str) -> TrainingSession | None:
        return next((x for x in self.sessions if x.id == id), None)

    # MARK: order

    def normalized(self) -> "HealthState":
        """Sorted the way the stores read them back, so states compare with ==."""
        s = self.copy()
        s.categories.sort(key=lambda x: x.id)
        s.exercises.sort(key=lambda x: x.id)
        s.supersets.sort(key=lambda x: x.id)
        s.ingredients.sort(key=lambda x: x.id)
        s.sessions.sort(key=lambda x: (x.date, x.order, x.id))
        s.workouts.sort(key=lambda x: (x.sessionId, x.order, x.id))
        s.meals.sort(key=lambda x: (x.date, x.id))
        s.dayTargets.sort(key=lambda x: x.date)
        s.weights.sort(key=lambda x: x.date)
        s.mealTypes.sort(key=lambda x: (x.order, x.id))
        for t in (s.sessionTemplates, s.mealTemplates, s.dayTemplates, s.weekTemplates, s.macroWeekTemplates):
            t.sort(key=lambda x: (x.createdAt, x.id), reverse=True)
        return s

    def copy(self) -> "HealthState":
        """A copy whose lists can change without touching this one (the records themselves are shared and never
        changed in place: rules build new ones with model_copy)."""
        return HealthState(
            categories=list(self.categories), exercises=list(self.exercises), supersets=list(self.supersets),
            ingredients=list(self.ingredients), sessions=list(self.sessions), workouts=list(self.workouts),
            meals=list(self.meals), dayTargets=list(self.dayTargets), macroTarget=self.macroTarget,
            weights=list(self.weights), mealTypes=list(self.mealTypes), manualDietDays=set(self.manualDietDays),
            sessionTemplates=list(self.sessionTemplates), mealTemplates=list(self.mealTemplates),
            dayTemplates=list(self.dayTemplates), weekTemplates=list(self.weekTemplates),
            macroWeekTemplates=list(self.macroWeekTemplates),
        )

    # MARK: 餐次

    @property
    def meal_type_list(self) -> list[MealType]:
        """Every meal type in display order (hidden ones included): the stored list, any built-in one missing from it
        added at the end, and any meal session used by a meal but unknown here added as a hidden custom type."""
        lst = list(DEFAULT_MEAL_TYPES) if not self.mealTypes else sorted(self.mealTypes, key=lambda x: (x.order, x.id))
        for d in DEFAULT_MEAL_TYPES:
            if not any(x.id == d.id for x in lst):
                lst.append(MealType(id=d.id, name=d.name, order=max((x.order for x in lst), default=-1) + 1,
                                    hidden=False, builtIn=True))
        for s in sorted({m.mealSession for m in self.meals}):
            if not any(x.id == s for x in lst):
                lst.append(MealType(id=s, name=s, order=max((x.order for x in lst), default=-1) + 1, hidden=True))
        return lst

    @property
    def visible_meal_types(self) -> list[MealType]:
        return [x for x in self.meal_type_list if not x.is_hidden]

    def meal_type(self, session: str) -> MealType | None:
        return next((x for x in self.meal_type_list if x.id == session), None)

    def meal_name(self, session: str) -> str:
        t = self.meal_type(session)
        return t.name if t else (default_meal_name(session) or session)

    def meal_order(self, session: str) -> int:
        """Position in the meal type list (unknown ones last)."""
        return next((i for i, x in enumerate(self.meal_type_list) if x.id == session), 1 << 62)

    # MARK: changes

    def apply(self, c: "HealthChanges") -> None:
        def upsert(lst: list[T], items: list[T], key=lambda x: x.id) -> None:
            for item in items:
                i = next((j for j, x in enumerate(lst) if key(x) == key(item)), None)
                if i is None:
                    lst.append(item)
                else:
                    lst[i] = item

        self.categories = [x for x in self.categories if x.id not in c.deleteCategoryIds]
        self.exercises = [x for x in self.exercises if x.id not in c.deleteExerciseIds]
        self.supersets = [x for x in self.supersets if x.id not in c.deleteSupersetIds]
        self.ingredients = [x for x in self.ingredients if x.id not in c.deleteIngredientIds]
        upsert(self.categories, c.categories)
        upsert(self.exercises, c.exercises)
        upsert(self.supersets, c.supersets)
        upsert(self.ingredients, c.ingredients)
        self.sessions = [x for x in self.sessions if x.id not in c.deleteSessionIds]
        upsert(self.sessions, c.sessions)
        self.workouts = [x for x in self.workouts if x.id not in c.deleteWorkoutIds]
        upsert(self.workouts, c.workouts)
        self.meals = [x for x in self.meals if x.id not in c.deleteMealIds]
        upsert(self.meals, c.meals)
        self.dayTargets = [x for x in self.dayTargets if x.date not in c.deleteDayTargetDates]
        upsert(self.dayTargets, c.dayTargets, key=lambda x: x.date)
        if c.macroTarget is not None:
            self.macroTarget = c.macroTarget
        if c.mealTypes is not None:
            self.mealTypes = list(c.mealTypes)
        self.manualDietDays = (self.manualDietDays - c.clearManualDietDays) | c.manualDietDays
        for name in ("sessionTemplates", "mealTemplates", "dayTemplates", "weekTemplates", "macroWeekTemplates"):
            lst = [x for x in getattr(self, name) if x.id not in c.deleteTemplateIds]
            upsert(lst, getattr(c, name))
            lst.sort(key=lambda x: (x.createdAt, x.id), reverse=True)
            setattr(self, name, lst)

    def applying(self, c: "HealthChanges") -> "HealthState":
        s = self.copy()
        s.apply(c)
        return s


@dataclass
class HealthChanges:
    """A set of writes produced by a rule and applied atomically by the store."""
    deleteCategoryIds: set[str] = field(default_factory=set)
    deleteExerciseIds: set[str] = field(default_factory=set)
    deleteSupersetIds: set[str] = field(default_factory=set)
    deleteIngredientIds: set[str] = field(default_factory=set)
    categories: list[ExerciseCategory] = field(default_factory=list)
    exercises: list[Exercise] = field(default_factory=list)
    supersets: list[SupersetExercise] = field(default_factory=list)
    ingredients: list[Ingredient] = field(default_factory=list)
    deleteSessionIds: set[str] = field(default_factory=set)
    sessions: list[TrainingSession] = field(default_factory=list)
    deleteWorkoutIds: set[str] = field(default_factory=set)
    workouts: list[Workout] = field(default_factory=list)
    deleteMealIds: set[str] = field(default_factory=set)
    meals: list[Meal] = field(default_factory=list)
    deleteDayTargetDates: set[str] = field(default_factory=set)
    dayTargets: list[DailyMacroTarget] = field(default_factory=list)
    macroTarget: MacroTarget | None = None
    mealTypes: list[MealType] | None = None  # replaces the whole 餐次 list when set
    clearManualDietDays: set[str] = field(default_factory=set)  # removed first, then added
    manualDietDays: set[str] = field(default_factory=set)
    deleteTemplateIds: set[str] = field(default_factory=set)  # any kind; deletes first, then upserts
    sessionTemplates: list[SessionTemplate] = field(default_factory=list)
    mealTemplates: list[MealTemplate] = field(default_factory=list)
    dayTemplates: list[DayTemplate] = field(default_factory=list)
    weekTemplates: list[WeekTemplate] = field(default_factory=list)
    macroWeekTemplates: list[MacroWeekTemplate] = field(default_factory=list)

    @property
    def is_empty(self) -> bool:
        return self == HealthChanges()
