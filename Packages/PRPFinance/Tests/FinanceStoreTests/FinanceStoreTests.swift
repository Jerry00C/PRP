import XCTest
import FinanceModel
import FinanceDomain
import FinanceStore

/// Storage as in Health: own SQLite file, one table per entity, indexes, schema version + migrations, atomic change sets.
final class FinanceStoreTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("prp-finance-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }
    private var path: String { dir.appendingPathComponent("finance.sqlite").path }

    private static let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs").appendingPathComponent("seed")
    private func seed() throws -> FinanceChanges {
        try FinanceSeed.changes(Data(contentsOf: Self.docs.appendingPathComponent("PRP_finance_seed.json")),
                                today: "2026-11-21", now: "2026-11-21T10:00:00+08:00")
    }

    func testFreshStore() throws {
        let store = try FinanceStore(path: path)
        XCTAssertEqual(try store.schemaVersion(), FinanceStore.latestVersion)
        let tables = try store.objectNames(type: "table")
        for t in ["meta", "currencies", "accounts", "categories", "entries", "stock_items", "stock_links", "stock_specs",
                  "stock_logs", "settlements"] { XCTAssertTrue(tables.contains(t), t) }
        let idx = try store.objectNames(type: "index")
        for i in ["idx_entries_date", "idx_entries_account", "idx_items_area", "idx_links_ingredient", "idx_specs_item",
                  "idx_specs_item_name", "idx_logs_item_date"] { XCTAssertTrue(idx.contains(i), i) }
        XCTAssertEqual(try store.loadState(), FinanceState())
        XCTAssertFalse(try store.isSeeded())
    }

    // 验收：种子后 4 种币种、支出 12 / 收入 5 个分类、家当 15 个物品、链接 9 条（重新打开后一致）
    func testSeedRoundTrip() throws {
        let store = try FinanceStore(path: path)
        let c = try seed()
        try store.apply(c)
        try store.markSeeded(at: "2026-11-21T10:00:00+08:00")
        let s = try FinanceStore(path: path).loadState()
        XCTAssertEqual(s, FinanceState().applying(c).normalized())
        XCTAssertEqual([s.currencies.count, s.categories.filter { $0.direction == .expense }.count,
                        s.categories.filter { $0.direction == .income }.count, s.items.count, s.links.count], [4, 12, 5, 15, 9])
        XCTAssertTrue(try FinanceStore(path: path).isSeeded())
    }

    func testEverythingRoundTrips() throws {
        let store = try FinanceStore(path: path)
        try store.apply(seed())
        var c = FinanceChanges()
        c.settings = FinanceSettings(displayCurrency: "SGD")
        c.accounts = [Account(id: "a1", institution: "星展银行 DBS", name: "多币种账户", accountType: .bank, currency: "SGD",
                              openingBalance: Decimal(string: "9000.50")!, openingDate: "2026-11-01")]
        c.entries = [Entry(id: "e1", direction: .expense, categoryId: "cat_grocery", accountId: "a1", amount: Decimal(string: "18.6")!,
                           currency: "SGD", accountAmount: Decimal(string: "18.6")!, occurredAt: "2026-11-18T19:20:00+08:00",
                           createdAt: "2026-11-18T19:21:00+08:00", updatedAt: "2026-11-18T19:21:00+08:00", note: "超市",
                           lines: [EntryLine(itemId: "i_egg", amount: Decimal(string: "4.2")!, note: "FairPrice", qty: 10),
                                   EntryLine(itemId: "i_pb", amount: Decimal(string: "4.95")!, spec: "Kraft 510g", status: .full,
                                             specInfo: SpecInfo(brand: "Kraft", size: 510, sizeUnit: .g))])]
        c.budget = Budget(weeklyByCategory: ["cat_grocery": Money(amount: 120, currency: "SGD")])
        c.specs = [StockSpec(id: "sp1", itemId: "i_milk", spec: "明治低脂 1L", brand: "明治", size: 1000, sizeUnit: .ml, status: .low)]
        c.logs = [StockLog(id: "l1", date: "2026-11-20", itemId: "i_egg", delta: 10, source: .settle, note: "x")]
        c.settlements = [Settlement(id: "st1", from: "2026-11-14", cutoff: "2026-11-20", settledAt: "2026-11-21T09:00:00+08:00", rowCount: 1)]
        c.lastCutoff = "2026-11-20"
        c.linksForItems = ["i_veg": StockIngredientLink(itemId: "i_veg", ingredientId: "veg"), "i_banana": nil]
        try store.apply(c)
        let expected = FinanceState().applying(try seed()).applying(c).normalized()
        XCTAssertEqual(try FinanceStore(path: path).loadState(), expected)
        XCTAssertEqual(try FinanceStore(path: path).loadState().account("a1")?.openingBalance, Decimal(string: "9000.50")!)
    }

    func testFailedChangeSetRollsBack() throws {
        let store = try FinanceStore(path: path)
        try store.apply(seed())
        var c = FinanceChanges()
        c.lastCutoff = "2026-11-20"
        c.specs = [StockSpec(id: "a", itemId: "i_pb", spec: "Skippy", status: .full),
                   StockSpec(id: "b", itemId: "i_pb", spec: "Skippy", status: .low)]   // same spec name twice for one item
        XCTAssertThrowsError(try store.apply(c))
        let s = try store.loadState()
        XCTAssertTrue(s.specs.isEmpty)
        XCTAssertNil(s.lastCutoff)
    }

    func testDeletes() throws {
        let store = try FinanceStore(path: path)
        try store.apply(seed())
        var c = FinanceChanges(); c.deleteItemIds = ["i_egg"]; c.deleteCurrencyCodes = ["CAD"]
        try store.apply(c)
        let s = try store.loadState()
        XCTAssertNil(s.item("i_egg"))
        XCTAssertFalse(s.links.contains { $0.itemId == "i_egg" })                 // its link goes with it
        XCTAssertNil(s.currency("CAD"))
    }

    func testLaterMigrationRunsOnce() throws {
        _ = try FinanceStore(path: path)
        let next = FinanceStore.Migration(version: FinanceStore.latestVersion + 1, sql: ["CREATE TABLE extra(id TEXT PRIMARY KEY)"])
        XCTAssertNoThrow(try FinanceStore(path: path, migrations: FinanceStore.migrations + [next]))
        XCTAssertNoThrow(try FinanceStore(path: path, migrations: FinanceStore.migrations + [next]))
        XCTAssertThrowsError(try FinanceStore(path: path))                         // newer database than this App
    }

    // 家当 areas (mock v6): own areas and changed built-in ones survive a reopen; an old file (version 1) is upgraded
    func testAreas() throws {
        var store: FinanceStore? = try FinanceStore(path: path)
        try store!.apply(try seed())
        var s = try store!.loadState()
        XCTAssertEqual(s.stockAreas.count, 6)
        try store!.apply(try StockAreas.save(AreaDraft(name: "阳台", icon: "leaf"), state: s, newId: { "area_1" }).get())
        s = try store!.loadState()
        try store!.apply(try StockAreas.save(AreaDraft(id: .fridge, name: "小冰箱", icon: "refrigerator"), state: s, newId: { "x" }).get())
        store = nil
        let again = try FinanceStore(path: path)
        let r = try again.loadState()
        XCTAssertEqual(r.stockAreas.map(\.name), ["小冰箱", "厨柜", "衣柜", "工作台", "浴室", "其他", "阳台"])
        try again.apply(try StockAreas.delete("area_1", state: r).get())
        XCTAssertNil(try again.loadState().stockArea("area_1"))

        let old = dir.appendingPathComponent("old.sqlite").path
        _ = try FinanceStore(path: old, migrations: Array(FinanceStore.migrations.prefix(1)))
        let upgraded = try FinanceStore(path: old)
        XCTAssertEqual(try upgraded.schemaVersion(), 2)
        XCTAssertTrue(try upgraded.objectNames(type: "table").contains("stock_areas"))
    }
}
