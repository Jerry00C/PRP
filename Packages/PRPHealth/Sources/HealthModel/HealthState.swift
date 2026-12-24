import Foundation

/// The persisted Health data (everything except the in-progress runtime and display preferences).
public struct HealthState: Equatable, Sendable {
    public var categories: [ExerciseCategory] = []
    public var exercises: [Exercise] = []
    public var supersets: [SupersetExercise] = []
    public var ingredients: [Ingredient] = []
    public var sessions: [TrainingSession] = []
    public var workouts: [Workout] = []
    public var meals: [Meal] = []
    public var dayTargets: [DailyMacroTarget] = []
    public var macroTarget: MacroTarget?
    public var weights: [WeightEntry] = []
    /// 餐次设置 as stored; empty = never changed. Read through `mealTypeList`.
    public var mealTypes: [MealType] = []
    /// Days whose meals were changed by hand (编辑整天 / 单餐编辑 / 删除 / 清空 / 不吃 / ＋ 安排); shown in the import
    /// preview, cleared when an import writes the day (mock v3 §5).
    public var manualDietDays: Set<String> = []
    /// 保存的计划 (mock v7, 2026-12-06), newest first.
    public var sessionTemplates: [SessionTemplate] = []
    public var mealTemplates: [MealTemplate] = []
    public var dayTemplates: [DayTemplate] = []
    public var weekTemplates: [WeekTemplate] = []
    public var macroWeekTemplates: [MacroWeekTemplate] = []

    public init() {}

    public func category(_ id: String) -> ExerciseCategory? { categories.first { $0.id == id } }
    public func exercise(_ id: String) -> Exercise? { exercises.first { $0.id == id } }
    public func superset(_ id: String) -> SupersetExercise? { supersets.first { $0.id == id } }
    public func ingredient(_ id: String) -> Ingredient? { ingredients.first { $0.id == id } }
    public func session(_ id: String) -> TrainingSession? { sessions.first { $0.id == id } }

    /// Sorted the way the stores read them back, so states can be compared with `==`.
    public func normalized() -> HealthState {
        var s = self
        s.categories.sort { $0.id < $1.id }
        s.exercises.sort { $0.id < $1.id }
        s.supersets.sort { $0.id < $1.id }
        s.ingredients.sort { $0.id < $1.id }
        s.sessions.sort { ($0.date, $0.order, $0.id) < ($1.date, $1.order, $1.id) }
        s.workouts.sort { ($0.sessionId, $0.order, $0.id) < ($1.sessionId, $1.order, $1.id) }
        s.meals.sort { ($0.date, $0.id) < ($1.date, $1.id) }
        s.dayTargets.sort { $0.date < $1.date }
        s.weights.sort { $0.date < $1.date }
        s.mealTypes.sort { ($0.order, $0.id) < ($1.order, $1.id) }
        s.sessionTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        s.mealTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        s.dayTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        s.weekTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        s.macroWeekTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        return s
    }

    /// Every meal type in display order (hidden ones included): the stored list, with any built-in one missing from it
    /// added at the end, and any meal session used by a meal but unknown here added as a hidden custom type.
    public var mealTypeList: [MealType] {
        var list = mealTypes.isEmpty ? MealType.defaults : mealTypes.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        for d in MealType.defaults where !list.contains(where: { $0.id == d.id }) {
            list.append(MealType(id: d.id, name: d.name, order: (list.map(\.order).max() ?? -1) + 1, hidden: false, builtIn: true))
        }
        for s in Set(meals.map(\.mealSession.rawValue)).sorted() where !list.contains(where: { $0.id == s }) {
            list.append(MealType(id: s, name: s, order: (list.map(\.order).max() ?? -1) + 1, hidden: true))
        }
        return list
    }

    /// Shown on the Diet page and in 整天计划.
    public var visibleMealTypes: [MealType] { mealTypeList.filter { !$0.isHidden } }

    public func mealType(_ s: MealSession) -> MealType? { mealTypeList.first { $0.id == s.rawValue } }
    public func mealName(_ s: MealSession) -> String { mealType(s)?.name ?? MealType.defaultName(s) ?? s.rawValue }
    /// Position in the meal type list (unknown ones last).
    public func mealOrder(_ s: MealSession) -> Int { mealTypeList.firstIndex { $0.id == s.rawValue } ?? Int.max }
}

/// A set of writes produced by a pure rule (import, finish, log …) and applied atomically by the store.
/// Deletes are applied before upserts.
public struct HealthChanges: Equatable, Sendable {
    public var deleteCategoryIds: Set<String> = []
    public var deleteExerciseIds: Set<String> = []
    public var deleteSupersetIds: Set<String> = []
    public var deleteIngredientIds: Set<String> = []
    public var categories: [ExerciseCategory] = []
    public var exercises: [Exercise] = []
    public var supersets: [SupersetExercise] = []
    public var ingredients: [Ingredient] = []
    public var deleteSessionIds: Set<String> = []
    public var sessions: [TrainingSession] = []
    public var deleteWorkoutIds: Set<String> = []
    public var workouts: [Workout] = []
    public var deleteMealIds: Set<String> = []
    public var meals: [Meal] = []
    public var deleteDayTargetDates: Set<String> = []
    public var dayTargets: [DailyMacroTarget] = []
    public var macroTarget: MacroTarget?
    /// Replaces the whole 餐次 list when set.
    public var mealTypes: [MealType]?
    /// 手动修改 markers for diet days: removed first, then added.
    public var clearManualDietDays: Set<String> = []
    public var manualDietDays: Set<String> = []
    /// 保存的计划: deletes (any kind) first, then upserts.
    public var deleteTemplateIds: Set<String> = []
    public var sessionTemplates: [SessionTemplate] = []
    public var mealTemplates: [MealTemplate] = []
    public var dayTemplates: [DayTemplate] = []
    public var weekTemplates: [WeekTemplate] = []
    public var macroWeekTemplates: [MacroWeekTemplate] = []

    public init() {}

    public var isEmpty: Bool { self == HealthChanges() }
}

extension HealthState {
    public mutating func apply(_ c: HealthChanges) {
        func upsert<T: Identifiable>(_ list: inout [T], _ items: [T]) where T.ID == String {
            for item in items {
                if let i = list.firstIndex(where: { $0.id == item.id }) { list[i] = item } else { list.append(item) }
            }
        }
        categories.removeAll { c.deleteCategoryIds.contains($0.id) }
        exercises.removeAll { c.deleteExerciseIds.contains($0.id) }
        supersets.removeAll { c.deleteSupersetIds.contains($0.id) }
        ingredients.removeAll { c.deleteIngredientIds.contains($0.id) }
        upsert(&categories, c.categories)
        upsert(&exercises, c.exercises)
        upsert(&supersets, c.supersets)
        upsert(&ingredients, c.ingredients)
        sessions.removeAll { c.deleteSessionIds.contains($0.id) }
        upsert(&sessions, c.sessions)
        workouts.removeAll { c.deleteWorkoutIds.contains($0.id) }
        upsert(&workouts, c.workouts)
        meals.removeAll { c.deleteMealIds.contains($0.id) }
        upsert(&meals, c.meals)
        dayTargets.removeAll { c.deleteDayTargetDates.contains($0.date) }
        for t in c.dayTargets {
            if let i = dayTargets.firstIndex(where: { $0.date == t.date }) { dayTargets[i] = t } else { dayTargets.append(t) }
        }
        if let t = c.macroTarget { macroTarget = t }
        if let t = c.mealTypes { mealTypes = t }
        manualDietDays.subtract(c.clearManualDietDays)
        manualDietDays.formUnion(c.manualDietDays)
        sessionTemplates.removeAll { c.deleteTemplateIds.contains($0.id) }; upsert(&sessionTemplates, c.sessionTemplates)
        mealTemplates.removeAll { c.deleteTemplateIds.contains($0.id) }; upsert(&mealTemplates, c.mealTemplates)
        dayTemplates.removeAll { c.deleteTemplateIds.contains($0.id) }; upsert(&dayTemplates, c.dayTemplates)
        weekTemplates.removeAll { c.deleteTemplateIds.contains($0.id) }; upsert(&weekTemplates, c.weekTemplates)
        macroWeekTemplates.removeAll { c.deleteTemplateIds.contains($0.id) }; upsert(&macroWeekTemplates, c.macroWeekTemplates)
        sessionTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        mealTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        dayTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        weekTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        macroWeekTemplates.sort { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }

    public func applying(_ c: HealthChanges) -> HealthState { var s = self; s.apply(c); return s }
}
