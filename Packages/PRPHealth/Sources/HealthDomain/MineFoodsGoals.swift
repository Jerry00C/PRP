import Foundation
import HealthModel

// Mine → 食物 (user answer A, 2026-11-21) and 目标.

public struct FoodRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var tags: [MacroTag]
    public var custom: Bool
    public var detail: String
    public var kcal: String
}

public struct FoodCounts: Equatable, Sendable, Codable {
    public var food: Int
    public var supplement: Int
    public var carb: Int
    public var protein: Int
    public var fat: Int
    public init(food: Int, supplement: Int, carb: Int, protein: Int, fat: Int) {
        self.food = food; self.supplement = supplement; self.carb = carb; self.protein = protein; self.fat = fat
    }
}

/// The food dialog. kcal is not typed: it is P×4 + C×4 + F×9.
public struct FoodDraft: Equatable, Sendable, Codable {
    public var id: String?
    public var name: String
    public var category: IngredientCategory
    public var unit: UnitKind
    public var protein: Double?
    public var carb: Double?
    public var fat: Double?
    public var tags: [MacroTag]

    public init(id: String?, name: String, category: IngredientCategory, unit: UnitKind, protein: Double?, carb: Double?, fat: Double?,
                tags: [MacroTag]) {
        self.id = id; self.name = name; self.category = category; self.unit = unit
        self.protein = protein; self.carb = carb; self.fat = fat; self.tags = tags
    }

    public init(ingredient g: Ingredient) {
        self.init(id: g.id, name: g.name, category: g.category, unit: g.unit.kind, protein: g.macro.protein, carb: g.macro.carb,
                  fat: g.macro.fat, tags: g.macroTags ?? [])
    }

    public var kcal: Double? {
        guard let p = protein, let c = carb, let f = fat else { return nil }
        return (MacroRules.kcal(protein: p, carb: c, fat: f) * 10).rounded() / 10
    }
}

public struct MacroInput: Equatable, Sendable, Codable {
    public var kcal: Double?
    public var protein: Double?
    public var carb: Double?
    public var fat: Double?
    public init(kcal: Double?, protein: Double?, carb: Double?, fat: Double?) {
        self.kcal = kcal; self.protein = protein; self.carb = carb; self.fat = fat
    }
    public init(_ m: Macro?) { self.init(kcal: m?.kcal, protein: m?.protein, carb: m?.carb, fat: m?.fat) }
}

public struct SplitPart: Equatable, Sendable, Codable {
    public var tag: MacroTag
    public var share: Double
    public var text: String
}

public struct GoalRow: Equatable, Sendable, Identifiable, Codable {
    public var id: String { date }
    public var date: String
    public var day: String
    public var weekday: String
    public var kcal: String
    public var detail: String
    public var own: Bool
    public init(date: String, day: String, weekday: String, kcal: String, detail: String, own: Bool) {
        self.date = date; self.day = day; self.weekday = weekday; self.kcal = kcal; self.detail = detail; self.own = own
    }
}

