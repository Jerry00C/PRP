import Foundation
import SQLite3
import Darwin

enum SQLValue: Equatable, Codable, Sendable {
    case text(String), integer(Int64), real(Double), null
    var string: String? { if case .text(let v) = self { return v }; return nil }
    var int: Int64? { if case .integer(let v) = self { return v }; return nil }
}
typealias SQLRow = [String: SQLValue]

// Confined to DatabaseStore. No escaping connection/statement handles.
final class SQLConnection {
    private var handle: OpaquePointer?
    let url: URL
    init(url: URL) throws {
        self.url = url
        let rc = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Cannot open database"
            if let handle { sqlite3_close(handle) }; handle = nil
            throw PRPError.database(message)
        }
        do {
            try execute("PRAGMA foreign_keys = ON")
            guard try query("PRAGMA journal_mode = WAL").first?["journal_mode"]?.string == "wal" else { throw PRPError.database("WAL unavailable") }
            try execute("PRAGMA synchronous = FULL")
            try execute("PRAGMA busy_timeout = 5000")
            guard try query("PRAGMA foreign_keys").first?["foreign_keys"]?.int == 1,
                  try query("PRAGMA synchronous").first?["synchronous"]?.int == 2,
                  try query("PRAGMA busy_timeout").first?["timeout"]?.int == 5000 else { throw PRPError.database("Database configuration failed") }
        } catch { try? close(); throw error }
    }
    deinit { if let handle { sqlite3_close_v2(handle) } }
    func close() throws {
        guard let handle else { return }
        guard sqlite3_close(handle) == SQLITE_OK else { throw PRPError.database("Database is busy; cannot close safely") }
        self.handle = nil
    }
    private func prepare(_ sql: String, _ args: [SQLValue]) throws -> OpaquePointer {
        guard let handle else { throw PRPError.database("Database is closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure() }
        guard sqlite3_bind_parameter_count(statement) == Int32(args.count) else { sqlite3_finalize(statement); throw PRPError.database("Wrong SQL parameter count") }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i,value) in args.enumerated() {
            let index = Int32(i+1), rc: Int32
            switch value {
            case .text(let v): rc = sqlite3_bind_text(statement,index,v,-1,transient)
            case .integer(let v): rc = sqlite3_bind_int64(statement,index,v)
            case .real(let v): rc = sqlite3_bind_double(statement,index,v)
            case .null: rc = sqlite3_bind_null(statement,index)
            }
            if rc != SQLITE_OK { sqlite3_finalize(statement); throw failure() }
        }
        return statement
    }
    private func failure() -> PRPError { .database(handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Database closed") }
    func execute(_ sql: String, _ args: [SQLValue] = []) throws {
        let statement = try prepare(sql,args); defer { sqlite3_finalize(statement) }
        let rc = sqlite3_step(statement)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw failure() }
    }
    func query(_ sql: String, _ args: [SQLValue] = []) throws -> [SQLRow] {
        let statement = try prepare(sql,args); defer { sqlite3_finalize(statement) }
        var rows: [SQLRow] = []
        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_DONE { return rows }
            guard rc == SQLITE_ROW else { throw failure() }
            var row: SQLRow = [:]
            for i in 0..<sqlite3_column_count(statement) {
                let key = String(cString: sqlite3_column_name(statement,i))
                switch sqlite3_column_type(statement,i) {
                case SQLITE_INTEGER: row[key] = .integer(sqlite3_column_int64(statement,i))
                case SQLITE_FLOAT: row[key] = .real(sqlite3_column_double(statement,i))
                case SQLITE_TEXT: row[key] = .text(String(cString: sqlite3_column_text(statement,i)))
                default: row[key] = .null
                }
            }
            rows.append(row)
        }
    }
    func transaction<T>(_ work: (SQLConnection) throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do { let result = try work(self); try execute("COMMIT"); return result }
        catch { try? execute("ROLLBACK"); throw error }
    }
    func snapshot(to destination: URL) throws {
        guard let handle, !FileManager.default.fileExists(atPath: destination.path) else { throw PRPError.database("Backup destination already exists or database closed") }
        var target: OpaquePointer?
        guard sqlite3_open(destination.path, &target) == SQLITE_OK, let target else { if let target { sqlite3_close(target) }; throw PRPError.database("Cannot create backup") }
        defer { sqlite3_close(target) }
        guard let backup = sqlite3_backup_init(target,"main",handle,"main") else { throw PRPError.database("Cannot initialize backup") }
        let rc = sqlite3_backup_step(backup,-1)
        let finished = sqlite3_backup_finish(backup)
        guard rc == SQLITE_DONE, finished == SQLITE_OK else { throw PRPError.database("Snapshot failed (\(rc), \(finished))") }
    }
}

actor DatabaseStore {
    private var connection: SQLConnection
    init(url: URL, migrations: [Migration] = Migration.all) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.recoverInterruptedRestore(at: url)
        let c = try SQLConnection(url: url)
        do { try Migration.run(on: c, migrations: migrations) } catch { try? c.close(); throw error }
        connection = c
    }
    static func applicationURL(fileManager: FileManager = .default) throws -> URL {
        try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("PRP/prp.sqlite")
    }
    func read<T: Sendable>(_ body: @Sendable (SQLConnection) throws -> T) throws -> T { try body(connection) }
    func transaction<T: Sendable>(_ body: @Sendable (SQLConnection) throws -> T) throws -> T { try connection.transaction(body) }
    func snapshot(to url: URL) throws { try connection.snapshot(to: url) }
    func close() throws { try connection.close() }
    func replace(with staging: URL, simulateFailure: Bool = false) throws {
        let live=connection.url, directory=live.deletingLastPathComponent()
        let rollback=directory.appendingPathComponent("restore-original.sqlite")
        let marker=directory.appendingPathComponent("restore.pending")
        if FileManager.default.fileExists(atPath:rollback.path) {
            try FileManager.default.moveItem(at:rollback,to:directory.appendingPathComponent("restore-rollback-\(UUID().uuidString).sqlite"))
        }
        try connection.snapshot(to:rollback)
        try Data("pending".utf8).write(to:marker,options:.atomic)
        do {
            try connection.close()
            guard rename(staging.path,live.path) == 0 else {throw PRPError.database("Cannot replace database: \(errno)")}
            if simulateFailure {throw PRPError.database("Injected replacement failure")}
            let reopened=try SQLConnection(url:live)
            do {
                guard try reopened.query("PRAGMA integrity_check").first?["integrity_check"]?.string == "ok",try reopened.query("PRAGMA foreign_key_check").isEmpty else{throw PRPError.database("Restored database failed its integrity check")}
            }catch{try? reopened.close();throw error}
            connection=reopened
            try FileManager.default.removeItem(at:marker)
        } catch {
            try? connection.close()
            try Self.recoverInterruptedRestore(at:live)
            connection=try SQLConnection(url:live)
            throw error
        }
    }
    static func recoverInterruptedRestore(at live:URL) throws {
        let directory=live.deletingLastPathComponent(),fm=FileManager.default
        let marker=directory.appendingPathComponent("restore.pending"),rollback=directory.appendingPathComponent("restore-original.sqlite")
        guard fm.fileExists(atPath:marker.path) else{return}
        guard fm.fileExists(atPath:rollback.path) else{throw PRPError.database("Interrupted restore needs its rollback snapshot; no data was reset")}
        let temporary=directory.appendingPathComponent("restore-recover-\(UUID().uuidString).sqlite")
        try fm.copyItem(at:rollback,to:temporary)
        // Quarantine any interrupted replacement WAL rather than combining it with the original snapshot.
        for suffix in ["-wal","-shm"] {
            let sidecar=URL(fileURLWithPath:live.path+suffix)
            if fm.fileExists(atPath:sidecar.path) {try fm.moveItem(at:sidecar,to:directory.appendingPathComponent("interrupted-\(UUID().uuidString)"+suffix))}
        }
        guard rename(temporary.path,live.path) == 0 else{throw PRPError.database("Cannot recover original database")}
        try fm.removeItem(at:marker)
    }
}
extension SQLValue {
    init(from decoder:Decoder)throws{
        let c=try decoder.singleValueContainer()
        if c.decodeNil(){self = .null}
        else if let i=try? c.decode(Int64.self){self = .integer(i)}
        else if let d=try? c.decode(Double.self),d.isFinite{self = .real(d)}
        else{self = .text(try c.decode(String.self))}
    }
    func encode(to encoder:Encoder)throws{var c=encoder.singleValueContainer();switch self{case .text(let v):try c.encode(v);case .integer(let v):try c.encode(v);case .real(let v):try c.encode(v);case .null:try c.encodeNil()}}
}
