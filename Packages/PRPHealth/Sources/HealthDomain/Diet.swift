import Foundation
import HealthModel

/// A rule said no; `message` is the toast.
public struct RuleError: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

extension Result where Failure == RuleError {
    public var failureText: String? { if case .failure(let e) = self { e.message } else { nil } }
}

public struct DayTarget: Equatable, Sendable {
    public var macro: Macro
    public var isDaily: Bool
    public init(macro: Macro, isDaily: Bool) { self.macro = macro; self.isDaily = isDaily }
}

public struct PickerGroup: Equatable, Sendable, Codable {
    public var title: String
    public var items: [Ingredient]
}

public enum DietRules {
    /// The amount a new row starts with: 100 g, or 1 of a per-piece food.
    public static func defaultQty(_ g: Ingredient) -> Double { g.unit.kind == .per100g ? 100 : 1 }
}

public enum DietFormat {
    /// 2,553
    public static func kcal(_ v: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v.rounded()))"
    }

    /// 197.5
    public static func grams1(_ v: Double) -> String { String(format: "%.1f", v) }

    public static func qty(_ q: Double?) -> String { q.map { NumberText.plain(($0 * 100).rounded() / 100) } ?? "适量" }

    public static func unit(_ k: UnitKind) -> String {
        switch k { case .per100g: "g"; case .piece: "个"; case .scoop: "scoop" }
    }

}

// MARK: - Diet page content

public struct IntakeCard: Equatable, Sendable, Codable {
    public var label: String
    public var dateText: String
    public var kcal: String
    public var target: String
    public var protein: String
    public var carb: String
    public var fat: String
    public init(label: String, dateText: String, kcal: String, target: String, protein: String, carb: String, fat: String) {
        self.label = label; self.dateText = dateText; self.kcal = kcal; self.target = target
        self.protein = protein; self.carb = carb; self.fat = fat
    }
}

public struct MealRow: Equatable, Sendable, Codable {
    public var name: String
    public var qty: String
    public var unit: String
    public var supplement: Bool
    public init(name: String, qty: String, unit: String, supplement: Bool) {
        self.name = name; self.qty = qty; self.unit = unit; self.supplement = supplement
    }
}

public enum MealCardKind: String, Equatable, Sendable, Codable { case meal, none, skipped }

public struct MealCard: Equatable, Sendable, Identifiable, Codable {
    public var id: String
    public var session: MealSession
    public var kind: MealCardKind
    public var name: String
    public var subtitle: String?          // none / skipped line
    public var note: String?
    public var status: String = ""
    public var logged = false
    public var canSkip = false
    public var rows: [MealRow] = []
    public var empty: String?
    public var dirty = false              // 「有未应用草稿」
    public var kcal = "0"
    public var pcf = ""
    public var button = ""
}

