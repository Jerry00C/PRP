import Foundation

// Types of docs/finance/finance-schema-spec.md. Names follow the Spec, not the mock's short keys.
// Money is Decimal (two decimals); quantities (g / 个) are Double.

/// A 家当 area: the 6 built-in ones (same ids as before) or one the user added (mock v6, 2026-11-29). Stored as its string.
public struct AreaId: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ raw: String) { rawValue = raw }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(rawValue) }
    public var description: String { rawValue }

    public static let fridge = AreaId("fridge"), pantry = AreaId("pantry"), closet = AreaId("closet")
    public static let workstation = AreaId("workstation"), bathroom = AreaId("bathroom"), other = AreaId("other")
}

/// An area as shown: name, icon (an SF Symbol of `StockAreas.icons`), order, hidden. Built-in ones can be renamed and hidden.
public struct StockArea: Codable, Equatable, Sendable, Identifiable {
    public var id: AreaId
    public var name: String
    public var icon: String
    public var order: Int
    public var hidden: Bool
    public var builtIn: Bool
    public init(id: AreaId, name: String, icon: String, order: Int, hidden: Bool = false, builtIn: Bool = false) {
        self.id = id; self.name = name; self.icon = icon; self.order = order; self.hidden = hidden; self.builtIn = builtIn
    }

    /// The 6 areas Finance always had (names and icons as before).
    public static let builtIns: [StockArea] = [
        (AreaId.fridge, "冰箱", "refrigerator"), (.pantry, "厨柜", "cabinet"), (.closet, "衣柜", "tshirt"),
        (.workstation, "工作台", "desktopcomputer"), (.bathroom, "浴室", "shower"), (.other, "其他", "shippingbox"),
    ].enumerated().map { i, a in StockArea(id: a.0, name: a.1, icon: a.2, order: i, builtIn: true) }
}

public struct Money: Codable, Equatable, Sendable {
    public var amount: Decimal
    public var currency: String
    public init(amount: Decimal, currency: String) { self.amount = amount; self.currency = currency }
}

// MARK: 币种与汇率

public struct Currency: Codable, Equatable, Sendable, Identifiable {
    public var id: String { code }
    public var code: String            // 3 capital letters
    public var name: String
    public var symbol: String
    public var rateToBase: Decimal     // 1 unit = ? CNY
    public var updatedAt: String
    public init(code: String, name: String, symbol: String, rateToBase: Decimal, updatedAt: String) {
        self.code = code; self.name = name; self.symbol = symbol; self.rateToBase = rateToBase; self.updatedAt = updatedAt
    }
}

public struct FinanceSettings: Codable, Equatable, Sendable {
    public var baseCurrency: String     // always CNY
    public var displayCurrency: String
    public init(baseCurrency: String = "CNY", displayCurrency: String = "CNY") {
        self.baseCurrency = baseCurrency; self.displayCurrency = displayCurrency
    }
}

// MARK: 钱袋

public enum AccountType: String, Codable, Sendable, CaseIterable { case bank, cash, wallet, credit, investment }

public struct Account: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var institution: String
    public var name: String?
    public var accountType: AccountType
    public var currency: String
    public var openingBalance: Decimal
    public var openingDate: String
    public var archived: Bool?
    public init(id: String, institution: String, name: String? = nil, accountType: AccountType, currency: String,
                openingBalance: Decimal, openingDate: String, archived: Bool? = nil) {
        self.id = id; self.institution = institution; self.name = name; self.accountType = accountType; self.currency = currency
        self.openingBalance = openingBalance; self.openingDate = openingDate; self.archived = archived
    }
}

public enum CategoryDirection: String, Codable, Sendable { case expense, income }

/// Spec `Category` (named FinanceCategory: `Category` clashes with the Objective-C runtime type on Apple platforms).
public struct FinanceCategory: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var icon: String
    public var direction: CategoryDirection
    public var order: Int
    public var archived: Bool?
    public init(id: String, name: String, icon: String, direction: CategoryDirection, order: Int, archived: Bool? = nil) {
        self.id = id; self.name = name; self.icon = icon; self.direction = direction; self.order = order; self.archived = archived
    }
}

public enum EntryDirection: String, Codable, Sendable { case expense, income, transfer }

public enum StockStatus: String, Codable, Sendable, CaseIterable { case full, low, out }

public enum SizeUnit: String, Codable, Sendable, CaseIterable { case g, ml, piece = "个" }

public struct SpecInfo: Codable, Equatable, Sendable {
    public var brand: String?
    public var size: Double?
    public var sizeUnit: SizeUnit?
    public var note: String?
    public init(brand: String? = nil, size: Double? = nil, sizeUnit: SizeUnit? = nil, note: String? = nil) {
        self.brand = brand; self.size = size; self.sizeUnit = sizeUnit; self.note = note
    }
}

public struct EntryLine: Codable, Equatable, Sendable {
    public var itemId: String
    public var amount: Decimal?         // transaction currency; required when lines span ≥ 2 areas
    public var note: String?
    public var qty: Double?             // kind = qty
    public var spec: String?            // kind = product
    public var status: StockStatus?
    public var specInfo: SpecInfo?      // a new spec
    public init(itemId: String, amount: Decimal? = nil, note: String? = nil, qty: Double? = nil, spec: String? = nil,
                status: StockStatus? = nil, specInfo: SpecInfo? = nil) {
        self.itemId = itemId; self.amount = amount; self.note = note; self.qty = qty; self.spec = spec
        self.status = status; self.specInfo = specInfo
    }
}

public struct Entry: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var direction: EntryDirection
    public var categoryId: String?      // required for expense / income
    public var accountId: String
    public var amount: Decimal          // transaction amount, positive
    public var currency: String         // transaction currency
    public var accountAmount: Decimal   // what actually left / entered the account, in the account's currency
    public var toAccountId: String?
    public var toAmount: Decimal?
    public var occurredAt: String       // ISO 8601 with offset; statistics use its local date
    public var createdAt: String
    public var updatedAt: String
    public var note: String?
    public var lines: [EntryLine]?
    public init(id: String, direction: EntryDirection, categoryId: String?, accountId: String, amount: Decimal, currency: String,
                accountAmount: Decimal, occurredAt: String, createdAt: String, updatedAt: String, note: String? = nil,
                lines: [EntryLine]? = nil) {
        self.id = id; self.direction = direction; self.categoryId = categoryId; self.accountId = accountId; self.amount = amount
        self.currency = currency; self.accountAmount = accountAmount; self.occurredAt = occurredAt; self.createdAt = createdAt
        self.updatedAt = updatedAt; self.note = note; self.lines = lines
    }

    /// Local date of `occurredAt` (YYYY-MM-DD as recorded).
    public var date: String { String(occurredAt.prefix(10)) }
}

/// Weekly budget per expense category. Weekly total = Σ categories; monthly = weekly ÷ 7 × days in month (not stored).
public struct Budget: Codable, Equatable, Sendable {
    public var weeklyByCategory: [String: Money]
    public init(weeklyByCategory: [String: Money] = [:]) { self.weeklyByCategory = weeklyByCategory }
}

// MARK: 家当

public enum StockKind: String, Codable, Sendable { case qty, product }
public enum StockUnit: String, Codable, Sendable { case g, piece = "个" }
public enum DeductBy: String, Codable, Sendable { case meal, manual }
public enum PrepKey: String, Codable, Sendable, CaseIterable { case chicken, rice, beef }

public struct StockItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var area: AreaId
    public var name: String
    public var kind: StockKind
    public var unit: StockUnit?
    public var deductBy: DeductBy?
    public var current: Double?
    public var lowAt: Double?
    public var prep: PrepKey?
    public var showRestock: Bool
    public init(id: String, area: AreaId, name: String, kind: StockKind, unit: StockUnit? = nil, deductBy: DeductBy? = nil,
                current: Double? = nil, lowAt: Double? = nil, prep: PrepKey? = nil, showRestock: Bool) {
        self.id = id; self.area = area; self.name = name; self.kind = kind; self.unit = unit; self.deductBy = deductBy
        self.current = current; self.lowAt = lowAt; self.prep = prep; self.showRestock = showRestock
    }
}

public struct StockIngredientLink: Codable, Equatable, Sendable {
    public var itemId: String
    public var ingredientId: String      // Health ingredient id (PRP_library.json)
    public init(itemId: String, ingredientId: String) { self.itemId = itemId; self.ingredientId = ingredientId }
}

public struct StockSpec: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var itemId: String
    public var spec: String
    public var brand: String?
    public var size: Double?
    public var sizeUnit: SizeUnit?
    public var note: String?
    public var status: StockStatus
    public init(id: String, itemId: String, spec: String, brand: String? = nil, size: Double? = nil, sizeUnit: SizeUnit? = nil,
                note: String? = nil, status: StockStatus) {
        self.id = id; self.itemId = itemId; self.spec = spec; self.brand = brand; self.size = size; self.sizeUnit = sizeUnit
        self.note = note; self.status = status
    }
}

public enum StockLogSource: String, Codable, Sendable { case settle, manual }

public struct StockLog: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var date: String
    public var itemId: String
    public var delta: Double?
    public var spec: String?
    public var status: StockStatus?
    public var source: StockLogSource
    public var note: String?
    public init(id: String, date: String, itemId: String, delta: Double? = nil, spec: String? = nil, status: StockStatus? = nil,
                source: StockLogSource, note: String? = nil) {
        self.id = id; self.date = date; self.itemId = itemId; self.delta = delta; self.spec = spec; self.status = status
        self.source = source; self.note = note
    }
}

public struct Settlement: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var from: String
    public var cutoff: String
    public var settledAt: String
    public var rowCount: Int
    public init(id: String, from: String, cutoff: String, settledAt: String, rowCount: Int) {
        self.id = id; self.from = from; self.cutoff = cutoff; self.settledAt = settledAt; self.rowCount = rowCount
    }
}

/// Seed 「备餐对应」: a frozen-prep kind → prep item, raw item, default raw→cooked ratio (used when Health has no batch).
public struct PrepMapping: Codable, Equatable, Sendable {
    public var key: PrepKey
    public var prepItemId: String
    public var rawItemId: String
    public var defaultRatio: Double
    public init(key: PrepKey, prepItemId: String, rawItemId: String, defaultRatio: Double) {
        self.key = key; self.prepItemId = prepItemId; self.rawItemId = rawItemId; self.defaultRatio = defaultRatio
    }
}
