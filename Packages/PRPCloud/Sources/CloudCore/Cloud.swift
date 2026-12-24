import Foundation

/// Which data a call is about (`items.module`).
public enum CloudModule: String, Sendable, CaseIterable {
    case health, mind
}

/// One row of `public.items`. `payload` is the record's JSON as the App encodes it.
public struct CloudRecord: Equatable, Sendable {
    public var kind: String
    public var id: String
    public var date: String?
    public var payload: Data
    public init(kind: String, id: String, date: String?, payload: Data) {
        self.kind = kind; self.id = id; self.date = date; self.payload = payload
    }
}

public struct CloudKey: Equatable, Hashable, Sendable {
    public var kind: String
    public var id: String
    public init(kind: String, id: String) { self.kind = kind; self.id = id }
}

/// One change set for `items_apply`: every row of the `clear` kinds goes first, then `delete`, then `upsert`.
public struct CloudOps: Equatable, Sendable {
    public var clear: [String] = []
    public var delete: [CloudKey] = []
    public var upsert: [CloudRecord] = []
    public init() {}
    public var isEmpty: Bool { clear.isEmpty && delete.isEmpty && upsert.isEmpty }

    /// Adds an upsert; a second one for the same row replaces the first (the database refuses duplicates).
    public mutating func put(_ r: CloudRecord) {
        if let i = upsert.firstIndex(where: { $0.kind == r.kind && $0.id == r.id }) { upsert[i] = r } else { upsert.append(r) }
    }

    public mutating func remove(_ kind: String, _ id: String) {
        let k = CloudKey(kind: kind, id: id)
        if !delete.contains(k) { delete.append(k) }
    }

    /// The JSON body of `p_ops`.
    func json() throws -> [String: Any] {
        [
            "clear": clear,
            "delete": delete.map { ["kind": $0.kind, "id": $0.id] },
            "upsert": try upsert.map { r -> [String: Any] in
                var o: [String: Any] = ["kind": r.kind, "id": r.id,
                                        "payload": try JSONSerialization.jsonObject(with: r.payload, options: .fragmentsAllowed)]
                o["date"] = r.date ?? NSNull()
                return o
            },
        ]
    }
}

public enum CloudError: Error, Equatable, Sendable {
    case network
    case signedOut
    case server(String)
    /// The backend said no, with a message for the user (「只能修改还没开始的训练」).
    case refused(String)

    public var message: String {
        switch self {
        case .network: return "没连上网，请稍后再试"
        case .signedOut: return "登录已过期，请重新登录"
        case .server(let m): return "服务器出错：\(m)"
        case .refused(let m): return m
        }
    }
}

/// Where Health / 一念 data lives: Supabase, or a file in UI tests.
public protocol ItemsAPI: Sendable {
    func load(_ module: CloudModule) async throws -> [CloudRecord]
    func apply(_ module: CloudModule, _ ops: CloudOps) async throws
}

/// Rows as JSON objects → records (payload re-encoded as JSON bytes).
func records(_ list: [[String: Any]]) throws -> [CloudRecord] {
    try list.map { o in
        guard let kind = o["kind"] as? String, let id = o["id"] as? String, let p = o["payload"] else {
            throw CloudError.server("数据格式不对")
        }
        return CloudRecord(kind: kind, id: id, date: o["date"] as? String,
                           payload: try JSONSerialization.data(withJSONObject: p, options: [.fragmentsAllowed, .sortedKeys]))
    }
}

// MARK: Supabase

/// Calls `rpc/items_load` and `rpc/items_apply` with the user's access token.
public final class SupabaseItems: ItemsAPI, @unchecked Sendable {
    private let url: URL
    private let anonKey: String
    private let token: @Sendable () async throws -> String
    private let http: URLSession

    public init(url: URL, anonKey: String, token: @escaping @Sendable () async throws -> String, session: URLSession = .shared) {
        self.url = url; self.anonKey = anonKey; self.token = token; self.http = session
    }

    public func load(_ module: CloudModule) async throws -> [CloudRecord] {
        let data = try await call("items_load", ["p_module": module.rawValue])
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CloudError.server("数据格式不对")
        }
        return try records(list)
    }

    public func apply(_ module: CloudModule, _ ops: CloudOps) async throws {
        guard !ops.isEmpty else { return }
        _ = try await call("items_apply", ["p_module": module.rawValue, "p_ops": try ops.json()])
    }

    private func call(_ fn: String, _ body: [String: Any]) async throws -> Data {
        var r = URLRequest(url: url.appendingPathComponent("rest/v1/rpc/\(fn)"))
        r.httpMethod = "POST"
        r.timeoutInterval = 20
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(anonKey, forHTTPHeaderField: "apikey")
        r.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, response: URLResponse
        do { (data, response) = try await http.data(for: r) }
        catch { throw CloudError.network }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Self.error(status: status, data: data) }
        return data
    }

    static func error(status: Int, data: Data) -> CloudError {
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (o?["message"] as? String) ?? "HTTP \(status)"
        if status == 401 || o?["code"] as? String == "28000" || message == "signed_out" { return .signedOut }
        return .server(message)
    }
}

// MARK: PRP backend

/// The same two calls through the PRP backend (backend/src/prp_backend/api_rows.py): `GET /v1/{module}/rows` and
/// `POST /v1/{module}/ops`. The backend checks the login, that every row is one it can read, and writes it with the
/// rest of its writes (one at a time per user, kept in change_log). Each change set gets its own Idempotency-Key.
public final class BackendItems: ItemsAPI, @unchecked Sendable {
    private let url: URL
    private let token: @Sendable () async throws -> String
    private let http: URLSession

    public init(url: URL, token: @escaping @Sendable () async throws -> String, session: URLSession = .shared) {
        self.url = url; self.token = token; self.http = session
    }

    public func load(_ module: CloudModule) async throws -> [CloudRecord] {
        let data = try await call("GET", "v1/\(module.rawValue)/rows", body: nil)
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CloudError.server("数据格式不对")
        }
        return try records(list)
    }

    public func apply(_ module: CloudModule, _ ops: CloudOps) async throws {
        guard !ops.isEmpty else { return }
        _ = try await call("POST", "v1/\(module.rawValue)/ops", body: try ops.json())
    }

    private func call(_ method: String, _ path: String, body: [String: Any]?) async throws -> Data {
        var r = URLRequest(url: url.appendingPathComponent(path))
        r.httpMethod = method
        r.timeoutInterval = 20
        r.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        r.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Time-Zone")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await http.data(for: r) }
        catch { throw CloudError.network }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Self.error(status: status, data: data) }
        return data
    }

    /// The backend answers `{error, message}`; anything else (a proxy page) becomes 「HTTP 502」.
    static func error(status: Int, data: Data) -> CloudError {
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status == 401 || o?["error"] as? String == "signed_out" { return .signedOut }
        return .server((o?["message"] as? String) ?? "HTTP \(status)")
    }
}

// MARK: file (UI tests)

/// The same two calls on a JSON file; data survives relaunches like the cloud does. Used with `--ui-test-id`.
public actor FileItems: ItemsAPI {
    private let url: URL
    public init(url: URL) { self.url = url }

    private func read() throws -> [String: [[String: Any]]] {
        guard let d = try? Data(contentsOf: url) else { return [:] }
        return (try JSONSerialization.jsonObject(with: d) as? [String: [[String: Any]]]) ?? [:]
    }

    public func load(_ module: CloudModule) async throws -> [CloudRecord] {
        try records(try read()[module.rawValue] ?? [])
    }

    public func apply(_ module: CloudModule, _ ops: CloudOps) async throws {
        guard !ops.isEmpty else { return }
        var all = try read()
        var rows = all[module.rawValue] ?? []
        let o = try ops.json()
        rows.removeAll { ops.clear.contains($0["kind"] as? String ?? "") }
        rows.removeAll { r in ops.delete.contains(CloudKey(kind: r["kind"] as? String ?? "", id: r["id"] as? String ?? "")) }
        for u in o["upsert"] as? [[String: Any]] ?? [] {
            rows.removeAll { $0["kind"] as? String == u["kind"] as? String && $0["id"] as? String == u["id"] as? String }
            rows.append(u)
        }
        all[module.rawValue] = rows
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: all).write(to: url, options: .atomic)
    }
}

// MARK: writer

/// Sends change sets one after another. The screen has already changed when `send` is called; when a write fails the
/// rest of the queue is dropped and `onFailure` runs once (the controller then reloads from the cloud).
@MainActor
public final class CloudWriter {
    private let api: ItemsAPI
    private let module: CloudModule
    private let onFailure: (CloudError) -> Void
    private var tail: Task<Void, Never>?
    private var generation = 0

    public init(api: ItemsAPI, module: CloudModule, onFailure: @escaping (CloudError) -> Void) {
        self.api = api; self.module = module; self.onFailure = onFailure
    }

    public func send(_ ops: CloudOps) {
        guard !ops.isEmpty else { return }
        let previous = tail, gen = generation, api = api, module = module
        tail = Task { [weak self] in
            await previous?.value
            guard let self, self.generation == gen else { return }
            do { try await api.apply(module, ops) }
            catch {
                guard self.generation == gen else { return }
                self.generation += 1
                self.onFailure(error as? CloudError ?? .network)
            }
        }
    }

    /// Waits for the queue, then sends and throws if it failed (start / finish training, import, clear).
    public func sendNow(_ ops: CloudOps) async throws {
        await idle()
        try await api.apply(module, ops)
    }

    /// Returns when everything queued so far has been sent (or dropped).
    public func idle() async { await tail?.value }
}
