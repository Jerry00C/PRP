import Foundation

// Diet & macro targets — mirrors "Diet 与 macro 目标" in the Spec.

/// A meal type id: the six built-in ones keep their ids; custom ones are `mt_<n>` (餐次设置, 2026-11-28).
public struct MealSession: RawRepresentable, Codable, Hashable, Sendable, CustomStringConvertible {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ raw: String) { self.rawValue = raw }

    public static let wakeup = MealSession("wakeup"), breakfast = MealSession("breakfast"), lunch = MealSession("lunch")
    public static let preWorkout = MealSession("preWorkout"), postWorkout = MealSession("postWorkout"), dinner = MealSession("dinner")
    /// The built-in six in their default order.
    public static let builtIn: [MealSession] = [.wakeup, .breakfast, .lunch, .preWorkout, .postWorkout, .dinner]

    public var isBuiltIn: Bool { MealSession.builtIn.contains(self) }
    public var description: String { rawValue }

    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }
}

/// 餐次: the configurable list. Built-in ones can be renamed, hidden and moved but not deleted.
public struct MealType: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var order: Int
    public var hidden: Bool?
    public var builtIn: Bool?

    public init(id: String, name: String, order: Int, hidden: Bool? = nil, builtIn: Bool? = nil) {
        self.id = id; self.name = name; self.order = order; self.hidden = hidden; self.builtIn = builtIn
    }

    public var session: MealSession { MealSession(id) }
    public var isHidden: Bool { hidden == true }
    public var isBuiltIn: Bool { MealSession(id).isBuiltIn }

    public static func defaultName(_ s: MealSession) -> String? {
        switch s.rawValue {
        case "wakeup": "Wake-up meal"; case "breakfast": "Breakfast"; case "lunch": "Lunch"
        case "preWorkout": "Pre-workout meal"; case "postWorkout": "Post-workout meal"; case "dinner": "Dinner"
        default: nil
        }
    }

    /// The built-in six as they are before any setting.
    public static let defaults: [MealType] = MealSession.builtIn.enumerated().map {
        MealType(id: $1.rawValue, name: defaultName($1)!, order: $0, hidden: false, builtIn: true)
    }
}

public struct Macro: Codable, Equatable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var carb: Double
    public var fat: Double

    public init(kcal: Double, protein: Double, carb: Double, fat: Double) {
        self.kcal = kcal; self.protein = protein; self.carb = carb; self.fat = fat
    }

    public static let zero = Macro(kcal: 0, protein: 0, carb: 0, fat: 0)
}

public enum IngredientCategory: String, Codable, Sendable { case food, supplement }

public enum UnitKind: String, Codable, Sendable, CaseIterable {
    case per100g, piece, scoop

    /// The only label allowed for each kind (Spec 导入 #8).
    public var label: String {
        switch self { case .per100g: "100 g"; case .piece: "1 个"; case .scoop: "1 scoop" }
    }
}

public struct IngredientUnit: Codable, Equatable, Sendable {
    public var kind: UnitKind
    public var label: String
    public init(kind: UnitKind) { self.kind = kind; self.label = kind.label }
    public init(kind: UnitKind, label: String) { self.kind = kind; self.label = label }
}

public enum MacroTag: String, Codable, Sendable, CaseIterable { case protein, carb, fat }

public struct Ingredient: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var category: IngredientCategory
    public var unit: IngredientUnit
    public var macro: Macro                 // per unit (100 g / 1 个 / 1 scoop)
    public var macroTags: [MacroTag]?       // nil / empty = derive from calorie share

    public init(id: String, name: String, category: IngredientCategory, unit: IngredientUnit, macro: Macro,
                macroTags: [MacroTag]? = nil) {
        self.id = id; self.name = name; self.category = category; self.unit = unit; self.macro = macro
        self.macroTags = (macroTags?.isEmpty ?? true) ? nil : macroTags
    }

    private enum K: String, CodingKey { case id, name, category, unit, macro, macroTags }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  category: try c.decode(IngredientCategory.self, forKey: .category),
                  unit: try c.decode(IngredientUnit.self, forKey: .unit), macro: try c.decode(Macro.self, forKey: .macro),
                  macroTags: try c.decodeIfPresent([MacroTag].self, forKey: .macroTags))
    }
}

public struct PortionItem: Codable, Equatable, Sendable {
    public var ingredientId: String
    public var qty: Double?                 // nil = 适量 (no macro)

    public init(ingredientId: String, qty: Double?) { self.ingredientId = ingredientId; self.qty = qty }

    private enum K: String, CodingKey { case ingredientId, qty }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(ingredientId, forKey: .ingredientId)
        try c.encode(qty, forKey: .qty)     // explicit null = 适量
    }
}

public enum MealStatus: String, Codable, Sendable { case planned, logged }

public struct LoggedMeal: Codable, Equatable, Sendable {
    public var items: [PortionItem]
    public var macro: Macro
    public var loggedAt: String
    public init(items: [PortionItem], macro: Macro, loggedAt: String) {
        self.items = items; self.macro = macro; self.loggedAt = loggedAt
    }
}

public struct Meal: Codable, Equatable, Sendable, Identifiable {
    public var id: String                   // "\(date):\(mealSession)"
    public var date: String
    public var mealSession: MealSession
    public var status: MealStatus
    public var items: [PortionItem]
    public var note: String?
    public var skipped: Bool?
    public var logged: LoggedMeal?

    public static func makeId(date: String, session: MealSession) -> String { "\(date):\(session.rawValue)" }

    public init(date: String, mealSession: MealSession, status: MealStatus = .planned, items: [PortionItem],
                note: String? = nil, skipped: Bool? = nil, logged: LoggedMeal? = nil) {
        self.id = Meal.makeId(date: date, session: mealSession)
        self.date = date; self.mealSession = mealSession; self.status = status; self.items = items
        self.note = note; self.skipped = skipped; self.logged = logged
    }

    public var isLogged: Bool { status == .logged || logged != nil }
}

public struct MacroTarget: Codable, Equatable, Sendable {
    public var macro: Macro
    public init(macro: Macro) { self.macro = macro }
}

public struct DailyMacroTarget: Codable, Equatable, Sendable {
    public var date: String
    public var macro: Macro
    public var note: String?
    public init(date: String, macro: Macro, note: String? = nil) { self.date = date; self.macro = macro; self.note = note }
}

public struct WeightEntry: Codable, Equatable, Sendable {
    public var date: String
    public var kg: Double
    public init(date: String, kg: Double) { self.date = date; self.kg = kg }
}

// Frozen prep: design unchanged for now; not linked to meals (manual usage only).
public enum FrozenPrepType: String, Codable, Sendable { case chickenMince, rice, beef }

public struct FrozenPrep: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var type: FrozenPrepType
    public var date: String
    public var rawG: Double
    public var cookedG: Double
    public var ratio: Double
    public var remainingG: Double
    public init(id: String, type: FrozenPrepType, date: String, rawG: Double, cookedG: Double, ratio: Double,
                remainingG: Double) {
        self.id = id; self.type = type; self.date = date; self.rawG = rawG; self.cookedG = cookedG
        self.ratio = ratio; self.remainingG = remainingG
    }
}

public struct FrozenAllocation: Codable, Equatable, Sendable {
    public var frozenPrepId: String
    public var grams: Double
    public init(frozenPrepId: String, grams: Double) { self.frozenPrepId = frozenPrepId; self.grams = grams }
}

public struct FrozenUsage: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var date: String
    public var type: FrozenPrepType
    public var grams: Double
    public var source: String               // 'manual'
    public var allocations: [FrozenAllocation]
    public init(id: String, date: String, type: FrozenPrepType, grams: Double, source: String = "manual",
                allocations: [FrozenAllocation]) {
        self.id = id; self.date = date; self.type = type; self.grams = grams; self.source = source
        self.allocations = allocations
    }
}
