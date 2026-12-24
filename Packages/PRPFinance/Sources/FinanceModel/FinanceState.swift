import Foundation

/// Everything Finance keeps locally.
public struct FinanceState: Equatable, Sendable {
    public var settings = FinanceSettings()
    public var currencies: [Currency] = []
    public var accounts: [Account] = []
    public var categories: [FinanceCategory] = []
    public var entries: [Entry] = []
    public var budget = Budget()
    public var items: [StockItem] = []
    public var links: [StockIngredientLink] = []
    public var specs: [StockSpec] = []
    public var logs: [StockLog] = []
    public var settlements: [Settlement] = []
    public var prepMap: [PrepMapping] = []
    public var activeAreas: [AreaId] = []
    /// Stored areas: the user's own and built-in ones they changed. Use `stockAreas` for the full list.
    public var areas: [StockArea] = []
    /// Currencies that came with the seed; only currencies added later can be deleted (Spec 币种与汇率).
    public var builtInCurrencies: [String] = []
    /// Last settled day; nil before the first settlement.
    public var lastCutoff: String?
    /// The day Finance was first opened (seed written); the first settlement starts here.
    public var startedOn: String?

    public init() {}

    public func currency(_ code: String) -> Currency? { currencies.first { $0.code == code } }
    public func account(_ id: String) -> Account? { accounts.first { $0.id == id } }
    public func category(_ id: String) -> FinanceCategory? { categories.first { $0.id == id } }
    public func item(_ id: String) -> StockItem? { items.first { $0.id == id } }

    /// All areas in order: the 6 built-in ones (as changed by the user) and the user's own.
    public var stockAreas: [StockArea] {
        let stored = Dictionary(areas.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let builtIn = StockArea.builtIns.map { stored[$0.id] ?? $0 }
        let own = areas.filter { a in !StockArea.builtIns.contains { $0.id == a.id } }
        return (builtIn + own).sorted { ($0.order, $0.id.rawValue) < ($1.order, $1.id.rawValue) }
    }
    public func stockArea(_ id: AreaId) -> StockArea? { stockAreas.first { $0.id == id } }
    public func areaName(_ id: AreaId) -> String { stockArea(id)?.name ?? id.rawValue }

    public func normalized() -> FinanceState {
        var s = self
        s.currencies.sort { $0.code < $1.code }
        s.accounts.sort { $0.id < $1.id }
        s.categories.sort { ($0.direction.rawValue, $0.order, $0.id) < ($1.direction.rawValue, $1.order, $1.id) }
        s.entries.sort { ($0.occurredAt, $0.id) < ($1.occurredAt, $1.id) }
        s.items.sort { $0.id < $1.id }
        s.links.sort { ($0.itemId, $0.ingredientId) < ($1.itemId, $1.ingredientId) }
        s.specs.sort { $0.id < $1.id }
        s.logs.sort { ($0.date, $0.id) < ($1.date, $1.id) }
        s.settlements.sort { $0.cutoff < $1.cutoff }
        s.prepMap.sort { $0.key.rawValue < $1.key.rawValue }
        s.areas.sort { ($0.order, $0.id.rawValue) < ($1.order, $1.id.rawValue) }
        return s
    }
}

/// Writes produced by a rule, applied in one transaction (deletes first).
public struct FinanceChanges: Equatable, Sendable {
    public var settings: FinanceSettings?
    public var currencies: [Currency] = []
    public var deleteCurrencyCodes: Set<String> = []
    public var accounts: [Account] = []
    public var deleteAccountIds: Set<String> = []
    public var categories: [FinanceCategory] = []
    public var entries: [Entry] = []
    public var deleteEntryIds: Set<String> = []
    public var budget: Budget?
    public var items: [StockItem] = []
    public var deleteItemIds: Set<String> = []
    /// Replaces all links of these items (an item has at most one link).
    public var linksForItems: [String: StockIngredientLink?] = [:]
    public var specs: [StockSpec] = []
    public var deleteSpecIds: Set<String> = []
    public var logs: [StockLog] = []
    public var settlements: [Settlement] = []
    public var prepMap: [PrepMapping] = []
    public var activeAreas: [AreaId]?
    public var areas: [StockArea] = []
    public var deleteAreaIds: Set<AreaId> = []
    public var builtInCurrencies: [String]?
    public var lastCutoff: String?
    public var startedOn: String?

    public init() {}
    public var isEmpty: Bool { self == FinanceChanges() }
}

extension FinanceState {
    public mutating func apply(_ c: FinanceChanges) {
        func upsert<T: Identifiable>(_ list: inout [T], _ items: [T]) where T.ID == String {
            for x in items { if let i = list.firstIndex(where: { $0.id == x.id }) { list[i] = x } else { list.append(x) } }
        }
        if let s = c.settings { settings = s }
        currencies.removeAll { c.deleteCurrencyCodes.contains($0.code) }
        upsert(&currencies, c.currencies)
        accounts.removeAll { c.deleteAccountIds.contains($0.id) }
        upsert(&accounts, c.accounts)
        upsert(&categories, c.categories)
        entries.removeAll { c.deleteEntryIds.contains($0.id) }
        upsert(&entries, c.entries)
        if let b = c.budget { budget = b }
        items.removeAll { c.deleteItemIds.contains($0.id) }
        links.removeAll { c.deleteItemIds.contains($0.itemId) }
        specs.removeAll { c.deleteItemIds.contains($0.itemId) || c.deleteSpecIds.contains($0.id) }
        upsert(&items, c.items)
        for (itemId, link) in c.linksForItems {
            links.removeAll { $0.itemId == itemId }
            if let link { links.append(link) }
        }
        upsert(&specs, c.specs)
        upsert(&logs, c.logs)
        upsert(&settlements, c.settlements)
        for m in c.prepMap { prepMap.removeAll { $0.key == m.key }; prepMap.append(m) }
        if let a = c.activeAreas { activeAreas = a }
        areas.removeAll { c.deleteAreaIds.contains($0.id) }
        for x in c.areas { if let i = areas.firstIndex(where: { $0.id == x.id }) { areas[i] = x } else { areas.append(x) } }
        if let b = c.builtInCurrencies { builtInCurrencies = b }
        if let d = c.lastCutoff { lastCutoff = d }
        if let d = c.startedOn { startedOn = d }
        areas.sort { ($0.order, $0.id.rawValue) < ($1.order, $1.id.rawValue) }
    }

    public func applying(_ c: FinanceChanges) -> FinanceState { var s = self; s.apply(c); return s }
}
