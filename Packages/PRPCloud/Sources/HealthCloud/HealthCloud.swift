import Foundation
import CloudCore
import HealthModel

/// Health rows (module 'health', from `GET /v1/health/rows`) → the state the App shows. Only reading: every change goes
/// through a backend route. `meta` holds macroTarget, mealTypes, manualDietDays and the display units (unit, runUnit).
public enum HealthCloud {
    public struct Loaded: Equatable, Sendable {
        public var state: HealthState
        /// Display settings stored as meta (unit, runUnit).
        public var prefs: [String: String]
    }

    /// Rows → state (normalized). Unknown kinds are skipped (a newer App may add some); a row that does not decode throws.
    public static func load(_ rows: [CloudRecord]) throws -> Loaded {
        let d = JSONDecoder()
        var s = HealthState()
        var prefs: [String: String] = [:]
        for r in rows {
            do {
                switch r.kind {
                case "categories": s.categories.append(try d.decode(ExerciseCategory.self, from: r.payload))
                case "exercises": s.exercises.append(try d.decode(Exercise.self, from: r.payload))
                case "supersets": s.supersets.append(try d.decode(SupersetExercise.self, from: r.payload))
                case "ingredients": s.ingredients.append(try d.decode(Ingredient.self, from: r.payload))
                case "sessions": s.sessions.append(try d.decode(TrainingSession.self, from: r.payload))
                case "workouts": s.workouts.append(try d.decode(Workout.self, from: r.payload))
                case "meals": s.meals.append(try d.decode(Meal.self, from: r.payload))
                case "day_targets": s.dayTargets.append(try d.decode(DailyMacroTarget.self, from: r.payload))
                case "weights": s.weights.append(try d.decode(WeightEntry.self, from: r.payload))
                case "session_templates": s.sessionTemplates.append(try d.decode(SessionTemplate.self, from: r.payload))
                case "meal_templates": s.mealTemplates.append(try d.decode(MealTemplate.self, from: r.payload))
                case "day_templates": s.dayTemplates.append(try d.decode(DayTemplate.self, from: r.payload))
                case "week_templates": s.weekTemplates.append(try d.decode(WeekTemplate.self, from: r.payload))
                case "macro_week_templates": s.macroWeekTemplates.append(try d.decode(MacroWeekTemplate.self, from: r.payload))
                case "meta":
                    switch r.id {
                    case "macroTarget": s.macroTarget = try d.decode(MacroTarget.self, from: r.payload)
                    case "mealTypes": s.mealTypes = try d.decode([MealType].self, from: r.payload)
                    case "manualDietDays": s.manualDietDays = Set(try d.decode([String].self, from: r.payload))
                    default: if let v = try? d.decode(String.self, from: r.payload) { prefs[r.id] = v }
                    }
                default: continue
                }
            } catch {
                throw CloudError.server("Health 数据读不出来（\(r.kind)/\(r.id)）")
            }
        }
        return Loaded(state: s.normalized(), prefs: prefs)
    }
}
