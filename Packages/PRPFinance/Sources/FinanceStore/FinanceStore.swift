import Foundation
import SQLite3
import FinanceModel

public struct FinanceStoreError: Error, CustomStringConvertible {
    public var description: String
}

/// Local Finance database, same approach as HealthStore: its own SQLite file, one table per entity with a JSON payload
/// plus indexed columns, `PRAGMA user_version` migrations, change sets applied in one transaction.
/// Not thread-safe: use it from one actor / queue.
public final class FinanceStore {
    public struct Migration {
        public var version: Int
        public var sql: [String]
        public init(version: Int, sql: [String]) { self.version = version; self.sql = sql }
    }

    public static let migrations: [Migration] = [
        Migration(version: 1, sql: [
            "CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)",
            "CREATE TABLE currencies(code TEXT PRIMARY KEY, payload TEXT NOT NULL)",
            "CREATE TABLE accounts(id TEXT PRIMARY KEY, currency TEXT NOT NULL, payload TEXT NOT NULL)",
            "CREATE TABLE categories(id TEXT PRIMARY KEY, payload TEXT NOT NULL)",
            "CREATE TABLE entries(id TEXT PRIMARY KEY, date TEXT NOT NULL, account_id TEXT NOT NULL, payload TEXT NOT NULL)",
            "CREATE INDEX idx_entries_date ON entries(date)",
            "CREATE INDEX idx_entries_account ON entries(account_id)",
            "CREATE TABLE stock_items(id TEXT PRIMARY KEY, area TEXT NOT NULL, payload TEXT NOT NULL)",
            "CREATE INDEX idx_items_area ON stock_items(area)",
            "CREATE TABLE stock_links(item_id TEXT PRIMARY KEY, ingredient_id TEXT NOT NULL)",
            "CREATE INDEX idx_links_ingredient ON stock_links(ingredient_id)",
            "CREATE TABLE stock_specs(id TEXT PRIMARY KEY, item_id TEXT NOT NULL, spec TEXT NOT NULL, payload TEXT NOT NULL)",
            "CREATE INDEX idx_specs_item ON stock_specs(item_id)",
            "CREATE UNIQUE INDEX idx_specs_item_name ON stock_specs(item_id, spec)",
            "CREATE TABLE stock_logs(id TEXT PRIMARY KEY, item_id TEXT NOT NULL, date TEXT NOT NULL, payload TEXT NOT NULL)",
            "CREATE INDEX idx_logs_item_date ON stock_logs(item_id, date)",
            "CREATE TABLE settlements(id TEXT PRIMARY KEY, cutoff TEXT NOT NULL, payload TEXT NOT NULL)",
        ]),
        // 家当 areas (mock v6, 2026-11-29): own areas and changed built-in ones.
        Migration(version: 2, sql: [
            "CREATE TABLE stock_areas(id TEXT PRIMARY KEY, ord INTEGER NOT NULL, payload TEXT NOT NULL)",
        ]),
    ]
    public static var latestVersion: Int { migrations.map(\.version).max() ?? 0 }

    private var db: OpaquePointer?
    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }()
    private let decoder = JSONDecoder()

    public init(path: String, migrations: [Migration] = FinanceStore.migrations) throws {
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(db)
            throw FinanceStoreError(description: msg)
        }
        try exec("PRAGMA journal_mode=WAL")
        try migrate(migrations)
    }

    deinit { sqlite3_close(db) }

    // MARK: schema

    public func schemaVersion() throws -> Int {
        try query("PRAGMA user_version") { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
    }

    private func migrate(_ migrations: [Migration]) throws {
        let current = try schemaVersion(), latest = migrations.map(\.version).max() ?? 0
        guard current <= latest else { throw FinanceStoreError(description: "Finance 数据库版本 \(current) 比 App 支持的 \(latest) 新") }
        for m in migrations.sorted(by: { $0.version < $1.version }) where m.version > current {
            try transaction {
                for s in m.sql { try exec(s) }
                try exec("PRAGMA user_version = \(m.version)")
            }
        }
    }

    public func objectNames(type: String) throws -> Set<String> {
        Set(try query("SELECT name FROM sqlite_master WHERE type = ?", [type]) { Self.text($0, 0) })
    }

    // MARK: read

    public func loadState() throws -> FinanceState {
        var s = FinanceState()
        if let v: FinanceSettings = try metaValue("settings") { s.settings = v }
        s.currencies = try payloads("SELECT payload FROM currencies")
        s.accounts = try payloads("SELECT payload FROM accounts")
        s.categories = try payloads("SELECT payload FROM categories")
        s.entries = try payloads("SELECT payload FROM entries")
        if let v: Budget = try metaValue("budget") { s.budget = v }
        s.items = try payloads("SELECT payload FROM stock_items")
        s.links = try query("SELECT item_id, ingredient_id FROM stock_links") {
            StockIngredientLink(itemId: Self.text($0, 0), ingredientId: Self.text($0, 1))
        }
        s.specs = try payloads("SELECT payload FROM stock_specs")
        s.logs = try payloads("SELECT payload FROM stock_logs")
        s.settlements = try payloads("SELECT payload FROM settlements")
        s.areas = try payloads("SELECT payload FROM stock_areas")
        if let v: [PrepMapping] = try metaValue("prepMap") { s.prepMap = v }
        if let v: [AreaId] = try metaValue("activeAreas") { s.activeAreas = v }
        if let v: [String] = try metaValue("builtInCurrencies") { s.builtInCurrencies = v }
        s.lastCutoff = try meta("lastCutoff")
        s.startedOn = try meta("startedOn")
        return s.normalized()
    }

    // MARK: write

    /// Applies a change set atomically (deletes first). Any failure rolls everything back.
    public func apply(_ c: FinanceChanges) throws {
        try transaction {
            if let v = c.settings { try setMeta("settings", json(v)) }
            for code in c.deleteCurrencyCodes { try run("DELETE FROM currencies WHERE code = ?", [code]) }
            for x in c.currencies { try upsert("currencies", ["code": x.code], x, key: "code") }
            for id in c.deleteAccountIds { try run("DELETE FROM accounts WHERE id = ?", [id]) }
            for x in c.accounts { try upsert("accounts", ["id": x.id, "currency": x.currency], x) }
            for x in c.categories { try upsert("categories", ["id": x.id], x) }
            for id in c.deleteEntryIds { try run("DELETE FROM entries WHERE id = ?", [id]) }
            for x in c.entries { try upsert("entries", ["id": x.id, "date": x.date, "account_id": x.accountId], x) }
            if let b = c.budget { try setMeta("budget", json(b)) }
            for id in c.deleteItemIds {
                try run("DELETE FROM stock_items WHERE id = ?", [id])
                try run("DELETE FROM stock_links WHERE item_id = ?", [id])
                try run("DELETE FROM stock_specs WHERE item_id = ?", [id])
            }
            for id in c.deleteSpecIds { try run("DELETE FROM stock_specs WHERE id = ?", [id]) }
            for x in c.items { try upsert("stock_items", ["id": x.id, "area": x.area.rawValue], x) }
            for (itemId, link) in c.linksForItems {
                try run("DELETE FROM stock_links WHERE item_id = ?", [itemId])
                if let link { try run("INSERT INTO stock_links(item_id, ingredient_id) VALUES(?, ?)", [link.itemId, link.ingredientId]) }
            }
            for x in c.specs { try upsert("stock_specs", ["id": x.id, "item_id": x.itemId, "spec": x.spec], x) }
            for x in c.logs { try upsert("stock_logs", ["id": x.id, "item_id": x.itemId, "date": x.date], x) }
            for x in c.settlements { try upsert("settlements", ["id": x.id, "cutoff": x.cutoff], x) }
            for id in c.deleteAreaIds { try run("DELETE FROM stock_areas WHERE id = ?", [id.rawValue]) }
            for x in c.areas { try upsert("stock_areas", ["id": x.id.rawValue, "ord": x.order], x) }
            if !c.prepMap.isEmpty {
                var all: [PrepMapping] = try metaValue("prepMap") ?? []
                for m in c.prepMap { all.removeAll { $0.key == m.key }; all.append(m) }
                try setMeta("prepMap", json(all))
            }
            if let a = c.activeAreas { try setMeta("activeAreas", json(a)) }
            if let b = c.builtInCurrencies { try setMeta("builtInCurrencies", json(b)) }
            if let d = c.lastCutoff { try setMeta("lastCutoff", d) }
            if let d = c.startedOn { try setMeta("startedOn", d) }
        }
    }

    public func isSeeded() throws -> Bool { try meta("seededAt") != nil }
    public func markSeeded(at timestamp: String) throws { try setMeta("seededAt", timestamp) }

    public func meta(_ key: String) throws -> String? {
        try query("SELECT value FROM meta WHERE key = ?", [key]) { Self.text($0, 0) }.first
    }

    public func setMeta(_ key: String, _ value: String) throws {
        try run("INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [key, value])
    }

    // MARK: helpers

    private func json<T: Encodable>(_ v: T) throws -> String { String(decoding: try encoder.encode(v), as: UTF8.self) }

    private func metaValue<T: Decodable>(_ key: String) throws -> T? {
        try meta(key).map { try decoder.decode(T.self, from: Data($0.utf8)) }
    }

    private func payloads<T: Decodable>(_ sql: String) throws -> [T] {
        try query(sql) { Self.text($0, 0) }.map { try decoder.decode(T.self, from: Data($0.utf8)) }
    }

    /// INSERT … ON CONFLICT(key) DO UPDATE — never `OR REPLACE`, which would silently drop rows clashing on a unique index.
    private func upsert<T: Encodable>(_ table: String, _ columns: [String: Any], _ value: T, key: String = "id") throws {
        var cols = columns.keys.sorted()
        var values = cols.map { columns[$0]! }
        cols.append("payload"); values.append(try json(value))
        let updates = cols.filter { $0 != key }.map { "\($0) = excluded.\($0)" }.joined(separator: ", ")
        try run("INSERT INTO \(table)(\(cols.joined(separator: ", "))) VALUES(\(cols.map { _ in "?" }.joined(separator: ", "))) "
                + "ON CONFLICT(\(key)) DO UPDATE SET \(updates)", values)
    }

    private var inTransaction = false

    private func transaction(_ body: () throws -> Void) throws {
        if inTransaction { try body(); return }
        try exec("BEGIN IMMEDIATE")
        inTransaction = true
        defer { inTransaction = false }
        do { try body(); try exec("COMMIT") } catch { try? exec("ROLLBACK"); throw error }
    }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw lastError(sql) }
    }

    private func run(_ sql: String, _ args: [Any] = []) throws {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw lastError(sql) }
    }

    private func query<T>(_ sql: String, _ args: [Any] = [], _ row: (OpaquePointer) throws -> T) throws -> [T] {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW { out.append(try row(stmt)) } else if rc == SQLITE_DONE { break } else { throw lastError(sql) }
        }
        return out
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func prepare(_ sql: String, _ args: [Any]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { throw lastError(sql) }
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            switch a {
            case let v as String: sqlite3_bind_text(stmt, idx, v, -1, Self.transient)
            case let v as Int: sqlite3_bind_int64(stmt, idx, Int64(v))
            case let v as Double: sqlite3_bind_double(stmt, idx, v)
            default: sqlite3_bind_null(stmt, idx)
            }
        }
        return stmt
    }

    private static func text(_ stmt: OpaquePointer, _ i: Int32) -> String {
        sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
    }

    private func lastError(_ sql: String) -> FinanceStoreError {
        FinanceStoreError(description: "\(String(cString: sqlite3_errmsg(db))) — \(sql.prefix(80))")
    }
}
