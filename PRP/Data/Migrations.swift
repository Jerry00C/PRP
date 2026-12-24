import Foundation
import CryptoKit

struct Migration: Sendable {
    let version: Int
    let statements: [String]
    var checksum: String { SHA256.hash(data: Data(statements.joined(separator: "\n").utf8)).map { String(format: "%02x", $0) }.joined() }
    static func run(on c: SQLConnection, migrations: [Migration]) throws {
        let current = Int(try c.query("PRAGMA user_version").first?["user_version"]?.int ?? 0)
        guard current <= (migrations.last?.version ?? 0) else { throw PRPError.database("Database is newer than this app") }
        if current > 0 {
            let applied = try c.query("SELECT version, checksum FROM schema_migrations ORDER BY version")
            guard applied.count == current else { throw PRPError.database("Migration history is inconsistent") }
            for row in applied {
                guard let m = migrations.first(where: { $0.version == Int(row["version"]?.int ?? -1) }), row["checksum"]?.string == m.checksum else { throw PRPError.database("Migration checksum mismatch") }
            }
        }
        let pending = migrations.filter { $0.version > current }
        if current > 0 && !pending.isEmpty {
            try c.snapshot(to: c.url.deletingLastPathComponent().appendingPathComponent("pre-migration-\(current)-\(UUID().uuidString).sqlite"))
        }
        try c.transaction { c in
            for m in pending {
                guard m.version == Int(try c.query("PRAGMA user_version").first?["user_version"]?.int ?? 0) + 1 else { throw PRPError.database("Nonsequential migration") }
                for sql in m.statements { try c.execute(sql) }
                try c.execute("INSERT INTO schema_migrations(version,checksum,applied_at) VALUES(?,?,?)", [.integer(Int64(m.version)),.text(m.checksum),.integer(Int64(Date().timeIntervalSince1970*1000))])
                try c.execute("PRAGMA user_version = \(m.version)")
            }
            guard try c.query("PRAGMA foreign_key_check").isEmpty,
                  try c.query("PRAGMA integrity_check").first?["integrity_check"]?.string == "ok" else { throw PRPError.database("Database integrity check failed") }
        }
    }
    static let foundation = Migration(version: 1, statements: [
        "CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY, checksum TEXT NOT NULL, applied_at INTEGER NOT NULL)",
        "CREATE TABLE profiles(id TEXT PRIMARY KEY, singleton INTEGER NOT NULL DEFAULT 1 UNIQUE CHECK(singleton=1), timezone TEXT NOT NULL, preferences TEXT NOT NULL DEFAULT '{}', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
        "CREATE TABLE app_settings(profile_id TEXT NOT NULL REFERENCES profiles(id), key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(profile_id,key))",
        "CREATE TABLE exercises(id TEXT PRIMARY KEY, name TEXT NOT NULL, equipment TEXT NOT NULL, load_basis TEXT NOT NULL CHECK(load_basis IN ('total','one_dumbbell','bodyweight','other')), archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1)), created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
        "CREATE TABLE foods(id TEXT PRIMARY KEY, name TEXT NOT NULL, state TEXT NOT NULL CHECK(state IN ('raw','cooked','readyToEat')), basis_milli INTEGER NOT NULL CHECK(basis_milli>0), unit TEXT NOT NULL CHECK(unit IN ('g','ml','piece')), nutrition TEXT NOT NULL, source TEXT NOT NULL, estimated INTEGER NOT NULL CHECK(estimated IN (0,1)), archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1)), created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
        "CREATE TABLE plans(id TEXT PRIMARY KEY, profile_id TEXT NOT NULL REFERENCES profiles(id), current_revision INTEGER NOT NULL CHECK(current_revision>0), effective_from TEXT NOT NULL, effective_to TEXT NOT NULL CHECK(effective_to>=effective_from), cycle_length INTEGER NOT NULL CHECK(cycle_length BETWEEN 1 AND 31), created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
        "CREATE TABLE plan_versions(id TEXT PRIMARY KEY, plan_id TEXT NOT NULL REFERENCES plans(id), revision INTEGER NOT NULL CHECK(revision>0), payload_hash TEXT NOT NULL, payload TEXT NOT NULL, source TEXT NOT NULL, created_at INTEGER NOT NULL, UNIQUE(plan_id,revision))",
        "CREATE TRIGGER immutable_plan_versions BEFORE UPDATE ON plan_versions BEGIN SELECT RAISE(ABORT,'Plan versions are immutable'); END"
    ])
    static let home = Migration(version: 2, statements: [
        "CREATE TABLE mood_entries(profile_id TEXT NOT NULL REFERENCES profiles(id), local_date TEXT NOT NULL, timezone TEXT NOT NULL, mood TEXT NOT NULL CHECK(mood IN ('calm','bright','energy','low','quiet')), created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, PRIMARY KEY(profile_id,local_date))"
    ])
    static let all = [foundation, home, training, diet, body, exchange, planV2, sessionFeel, mine, healthV3]
}
