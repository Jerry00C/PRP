# prp_health v3 — as implemented (2026-11-21)

The spec (`PRP Health — Data Schema & Logic Spec (Train focus).md`) leaves import/export open. The app implements the
file shape used by `PRP_UI_Mock.html`. Field names and units follow the spec's TypeScript types (camelCase, kg,
seconds, seconds per km, bpm, cooked grams).

```json
{
  "schemaVersion": 3, "type": "prp_health",
  "module": "health", "exportedAt": "2026-11-21T09:00:00+08:00", "period": { "from": "2026-11-15", "to": "2026-11-21" },
  "macroTarget": { "macro": { "kcal": 2400, "protein": 180, "carb": 275, "fat": 65 } },
  "dailyMacroTargets": [ { "date": "2026-11-22", "macro": { … }, "note": "Rest day" } ],
  "categories": [ ExerciseCategory ], "exercises": [ Exercise ], "supersets": [ SupersetExercise ],
  "sessions": [ TrainingSession ], "workouts": [ Workout ],
  "savedMeals": [ { "id", "name", "mealSession", "items": [ { "ingredientId", "qty" } ], "macro" } ],
  "meals": [ Meal ], "weights": [ { "date", "kg" } ],
  "ingredients": [ { "id", "name", "unit": { "kind": "per100g|per100ml|piece|scoop", "label": "100 g" }, "macro", "category", "macroTag" } ],
  "records": { "frozenPreps": [ FrozenPrep ], "frozenUsages": [ FrozenUsage ] }
}
```

Every key except `schemaVersion` and `type` is optional; at least one data key is required.

## Import rules

- Limits: file ≤ 2 MB; categories ≤ 500, exercises ≤ 1000, supersets ≤ 200 (2–6 variants, rounds 1–20), sessions ≤ 3000,
  workouts ≤ 5000, meals ≤ 5000, weights and daily targets ≤ 3660.
- Settings: setsReps sets 1–20, reps 1–200, weightKg 0–1000, rir 0–10, restSec 0–1800; timed 1–60 sets of 1–3600 s;
  run 1–30 segments of 0.1–300 min, `targetPaceSec` is recomputed from `targetSpeed` + `speedUnit`.
- Sessions: unique id, `(date, order)` unique, `avgHeartRate` only on run (integer 30–250).
- Workouts: unique id, existing `sessionId`, `(sessionId, order)` unique, exactly one of `exerciseId` /
  `supersetExerciseId`, every variant's type equals the session type, `skipReason` only on `skipped` (≤ 200),
  `actual` kept only on `done`.
- Meals: `(date, mealSession)` unique; `planned` needs `savedMealId`, `suggested` needs `suggestedItems`, `logged`
  needs `logged.items`. Foods must be built-in, existing custom foods or listed in `ingredients`.
- Videos: YouTube and http(s) links are kept; local `file` videos are dropped (they stay on the recording device).
- `records` are exported for analysis and ignored on import.

## Merge

Only dates in both the selected range and the file are written. The library, custom foods and saved meals merge by id
(an existing video and PR are kept when the file has none). Planned sessions on imported dates are replaced; done and
in-progress sessions are never replaced (a clashing `order` moves up). Weights and daily targets replace by date.
Unlogged meals on imported dates are replaced; logged meals are never replaced. The page asks before overwriting.
