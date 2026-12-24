import Foundation

// 保存的计划 (docs/mocks/PRP_UI_Mock_v7_Plans.html §5–§7, 2026-12-06): a training, one meal, one day of meals, a week of
// meals and a week of calorie targets, saved to add again later. All in one table (`templates`, by kind).

public struct TemplateItem: Codable, Equatable, Sendable {
    public var exerciseId: String?
    public var supersetId: String?
    public init(exerciseId: String? = nil, supersetId: String? = nil) { self.exerciseId = exerciseId; self.supersetId = supersetId }
}

public struct SessionTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var type: CategoryType
    public var title: String?
    public var plannedStart: String?
    public var plannedMin: Int?
    public var video: SessionVideo?
    public var items: [TemplateItem]
    public var createdAt: String
    public var uses: Int
    public init(id: String, name: String, type: CategoryType, title: String? = nil, plannedStart: String? = nil, plannedMin: Int? = nil,
                video: SessionVideo? = nil, items: [TemplateItem], createdAt: String, uses: Int = 0) {
        self.id = id; self.name = name; self.type = type; self.title = title; self.plannedStart = plannedStart; self.plannedMin = plannedMin
        self.video = video; self.items = items; self.createdAt = createdAt; self.uses = uses
    }
}

/// One meal of a saved day / week.
public struct DayMeals: Codable, Equatable, Sendable {
    public var mealSession: MealSession
    public var items: [PortionItem]
    public var note: String?
    public init(mealSession: MealSession, items: [PortionItem], note: String? = nil) { self.mealSession = mealSession; self.items = items; self.note = note }
}

public struct MealTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var items: [PortionItem]
    public var createdAt: String
    public var uses: Int
    public init(id: String, name: String, items: [PortionItem], createdAt: String, uses: Int = 0) {
        self.id = id; self.name = name; self.items = items; self.createdAt = createdAt; self.uses = uses
    }
}

public struct DayTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var meals: [DayMeals]
    public var createdAt: String
    public var uses: Int
    public init(id: String, name: String, meals: [DayMeals], createdAt: String, uses: Int = 0) {
        self.id = id; self.name = name; self.meals = meals; self.createdAt = createdAt; self.uses = uses
    }
}

/// Monday … Sunday.
public struct WeekTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var days: [[DayMeals]]
    public var createdAt: String
    public var uses: Int
    public init(id: String, name: String, days: [[DayMeals]], createdAt: String, uses: Int = 0) {
        self.id = id; self.name = name; self.days = days; self.createdAt = createdAt; self.uses = uses
    }
}

/// Monday … Sunday; nil = the day uses the total target.
public struct MacroWeekTemplate: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var days: [Macro?]
    public var createdAt: String
    public var uses: Int
    public init(id: String, name: String, days: [Macro?], createdAt: String, uses: Int = 0) {
        self.id = id; self.name = name; self.days = days; self.createdAt = createdAt; self.uses = uses
    }
}
