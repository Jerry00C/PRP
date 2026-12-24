import Foundation
import HealthModel

// 饮食：保存一餐 / 一天 / 一周 (docs/mocks/PRP_UI_Mock_v7_Plans.html §6, 2026-12-06). You pick which meals (logged ones by
// default; planned or 不吃 ones can be picked too), change the details, and later add them: everything on those days
// (or that meal) is replaced — logged meals are unlogged first.

public enum DietTemplateKind: String, Equatable, Sendable, Codable { case meal, day, week }

public enum MealPickStatus: String, Equatable, Sendable, Codable { case logged, skipped, planned }

/// A meal to pick on 「保存…」 step 1.
public struct MealPick: Equatable, Sendable, Identifiable, Codable {
    public var id: String              // the meal session
    public var session: MealSession
    public var name: String
    public var status: MealPickStatus
    public var items: String           // 「Oats 30 g · Whole Egg 2 个」
    public var kcal: Int
}

/// Step 2 / 模板管理: what will be saved. `days` has 1 day (a meal or a day) or 7 (a week, Monday first).
public struct DietTemplateDraft: Equatable, Sendable, Codable {
    public var id: String?
    public var kind: DietTemplateKind
    public var name: String
    public var days: [[DayMeals]]
    public init(id: String? = nil, kind: DietTemplateKind, name: String, days: [[DayMeals]]) {
        self.id = id; self.kind = kind; self.name = name; self.days = days
    }
}

