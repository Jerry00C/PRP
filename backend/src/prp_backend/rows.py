"""Rows of Supabase `items` ⇄ models. kind names are the ones the Swift App writes (Packages/PRPCloud)."""
from __future__ import annotations

from typing import Any

from pydantic import TypeAdapter

from prp_backend.health import model as h
from prp_backend.mind import model as m

HEALTH_KINDS: dict[str, type[h.Model]] = {
    "categories": h.ExerciseCategory, "exercises": h.Exercise, "supersets": h.SupersetExercise,
    "ingredients": h.Ingredient, "sessions": h.TrainingSession, "workouts": h.Workout, "meals": h.Meal,
    "day_targets": h.DailyMacroTarget, "weights": h.WeightEntry,
    "session_templates": h.SessionTemplate, "meal_templates": h.MealTemplate, "day_templates": h.DayTemplate,
    "week_templates": h.WeekTemplate, "macro_week_templates": h.MacroWeekTemplate,
}
MIND_KINDS: dict[str, type[h.Model]] = {"moods": m.MindMood, "entries": m.MindEntry}

_META = {
    "macroTarget": TypeAdapter(h.MacroTarget),
    "mealTypes": TypeAdapter(list[h.MealType]),
    "manualDietDays": TypeAdapter(list[str]),
}


def decode(module: str, kind: str, id: str, payload: Any) -> Any:
    """One row's payload → model (meta: the value for that key; a display setting stays a string)."""
    if module == "mind":
        return MIND_KINDS[kind].model_validate(payload)
    if kind == "meta":
        a = _META.get(id)
        return a.validate_python(payload) if a else str(payload)
    return HEALTH_KINDS[kind].model_validate(payload)


def encode(value: Any) -> Any:
    """Model → JSON payload, as Swift writes it."""
    if isinstance(value, h.Model):
        return value.dump()
    if isinstance(value, list):
        return [encode(v) for v in value]
    return value


# MARK: Health state ⇄ rows (Packages/PRPCloud/Sources/HealthCloud)

from dataclasses import dataclass, field as _field  # noqa: E402

from prp_backend.health.state import HealthChanges, HealthState  # noqa: E402

TEMPLATE_KINDS = ["session_templates", "meal_templates", "day_templates", "week_templates", "macro_week_templates"]
_TEMPLATE_FIELDS = dict(zip(TEMPLATE_KINDS, ["sessionTemplates", "mealTemplates", "dayTemplates", "weekTemplates",
                                             "macroWeekTemplates"]))
DATA_KINDS = ["categories", "exercises", "supersets", "ingredients", "sessions", "workouts", "meals", "day_targets",
              "weights"] + TEMPLATE_KINDS
STATE_META = ["macroTarget", "mealTypes", "manualDietDays"]


@dataclass
class Row:
    kind: str
    id: str
    date: str | None
    payload: Any


@dataclass
class Ops:
    """One change set for the database: every row of the `clear` kinds first, then `delete`, then `upsert`."""
    clear: list[str] = _field(default_factory=list)
    delete: list[tuple[str, str]] = _field(default_factory=list)
    upsert: list[Row] = _field(default_factory=list)

    @property
    def is_empty(self) -> bool:
        return not (self.clear or self.delete or self.upsert)

    def put(self, r: Row) -> None:
        """A second upsert of the same row replaces the first (the database refuses duplicates)."""
        for i, x in enumerate(self.upsert):
            if (x.kind, x.id) == (r.kind, r.id):
                self.upsert[i] = r
                return
        self.upsert.append(r)

    def remove(self, kind: str, id: str) -> None:
        if (kind, id) not in self.delete:
            self.delete.append((kind, id))

    def json(self) -> dict[str, Any]:
        return {"clear": self.clear, "delete": [{"kind": k, "id": i} for k, i in self.delete],
                "upsert": [{"kind": r.kind, "id": r.id, "date": r.date, "payload": r.payload} for r in self.upsert]}


def health_ops(c: HealthChanges, after: HealthState) -> Ops:
    """The rows for one change set; `after` is the state with it applied (manualDietDays is sent whole)."""
    o = Ops()
    for ids, kind in ((c.deleteSupersetIds, "supersets"), (c.deleteExerciseIds, "exercises"),
                      (c.deleteCategoryIds, "categories"), (c.deleteIngredientIds, "ingredients"),
                      (c.deleteWorkoutIds, "workouts"), (c.deleteSessionIds, "sessions"), (c.deleteMealIds, "meals"),
                      (c.deleteDayTargetDates, "day_targets")):
        for i in sorted(ids):
            o.remove(kind, i)
    for i in sorted(c.deleteTemplateIds):
        for k in TEMPLATE_KINDS:
            o.remove(k, i)
    for kind, items, dated in (("categories", c.categories, False), ("exercises", c.exercises, False),
                               ("supersets", c.supersets, False), ("ingredients", c.ingredients, False),
                               ("sessions", c.sessions, True), ("workouts", c.workouts, False),
                               ("meals", c.meals, True)):
        for x in items:
            o.put(Row(kind, x.id, x.date if dated else None, x.dump()))
    for x in c.dayTargets:
        o.put(Row("day_targets", x.date, x.date, x.dump()))
    for kind, name in _TEMPLATE_FIELDS.items():
        for x in getattr(c, name):
            o.put(Row(kind, x.id, None, x.dump()))
    if c.macroTarget is not None:
        o.put(Row("meta", "macroTarget", None, c.macroTarget.dump()))
    if c.mealTypes is not None:
        o.put(Row("meta", "mealTypes", None, [t.dump() for t in c.mealTypes]))
    if c.clearManualDietDays or c.manualDietDays:
        o.put(Row("meta", "manualDietDays", None, sorted(after.manualDietDays)))
    return o


def health_clear_all() -> Ops:
    """Home → Health 🗑 Clear: every record and the diet settings; the display units stay."""
    o = Ops(clear=list(DATA_KINDS))
    for k in STATE_META:
        o.remove("meta", k)
    return o


def health_pref(key: str, value: str) -> Ops:
    o = Ops()
    o.put(Row("meta", key, None, value))
    return o


@dataclass
class LoadedHealth:
    state: HealthState
    prefs: dict[str, str]


def health_load(rows_: list[dict[str, Any]]) -> LoadedHealth:
    """Rows ({kind, id, payload}) → normalized state + display settings. Unknown kinds are skipped; a row that does not
    decode raises ValueError naming it."""
    s = HealthState()
    prefs: dict[str, str] = {}
    lists = {"categories": s.categories, "exercises": s.exercises, "supersets": s.supersets,
             "ingredients": s.ingredients, "sessions": s.sessions, "workouts": s.workouts, "meals": s.meals,
             "day_targets": s.dayTargets, "weights": s.weights,
             **{k: getattr(s, f) for k, f in _TEMPLATE_FIELDS.items()}}
    for r in rows_:
        kind, id_ = r["kind"], r["id"]
        try:
            if kind == "meta":
                if id_ == "macroTarget":
                    s.macroTarget = decode("health", kind, id_, r["payload"])
                elif id_ == "mealTypes":
                    s.mealTypes = decode("health", kind, id_, r["payload"])
                elif id_ == "manualDietDays":
                    s.manualDietDays = set(decode("health", kind, id_, r["payload"]))
                elif isinstance(r["payload"], str):
                    prefs[id_] = r["payload"]
            elif kind in lists:
                lists[kind].append(decode("health", kind, id_, r["payload"]))
        except Exception as e:  # noqa: BLE001
            raise ValueError(f"Health 数据读不出来（{kind}/{id_}）") from e
    return LoadedHealth(state=s.normalized(), prefs=prefs)


# MARK: 一念 state ⇄ rows (Packages/PRPCloud/Sources/MindCloud)

from prp_backend.mind.state import MindChanges, MindState  # noqa: E402


def mind_ops(c: MindChanges) -> Ops:
    o = Ops()
    for i in sorted(c.deleteEntryIds):
        o.remove("entries", i)
    for i in sorted(c.deleteMoodIds):
        o.remove("moods", i)
    for x in c.moods:
        o.put(Row("moods", x.id, None, x.dump()))
    for x in c.entries:
        o.put(Row("entries", x.id, x.date, x.dump()))
    return o


def mind_load(rows_: list[dict[str, Any]]) -> MindState:
    s = MindState()
    for r in rows_:
        try:
            if r["kind"] == "moods":
                s.moods.append(decode("mind", "moods", r["id"], r["payload"]))
            elif r["kind"] == "entries":
                s.entries.append(decode("mind", "entries", r["id"], r["payload"]))
        except Exception as e:  # noqa: BLE001
            raise ValueError(f"一念数据读不出来（{r['kind']}/{r['id']}）") from e
    return s.normalized()
