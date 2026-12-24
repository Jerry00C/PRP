import Foundation

/// What a write answered: `result` (the route's own answer, JSON) and the rows it changed (`changes`, the same shape as
/// a change set), so a screen holding rows can patch its copy.
public struct WriteAnswer: Sendable {
    public let result: Data
    public let changes: CloudOps

    public func decode<T: Decodable>(_ type: T.Type) throws -> T { try API.decoder.decode(T.self, from: result) }
    /// `result.id`, `result.sessionId` …
    public func string(_ key: String) -> String? {
        ((try? JSONSerialization.jsonObject(with: result, options: .fragmentsAllowed)) as? [String: Any])?[key] as? String
    }
}

/// The PRP backend (backend/src/prp_backend): every rule and every computed value lives there; the App sends what the
/// user wants to do and shows what comes back. Each request carries the Supabase login and the user's time zone; each
/// write gets its own Idempotency-Key. A refusal (422 / 409 / 404) comes back as `CloudError.refused(中文)`.
public final class API: @unchecked Sendable {
    public let url: URL
    private let token: @Sendable () async throws -> String
    private let http: URLSession
    private let timeZone: @Sendable () -> String

    public init(url: URL, token: @escaping @Sendable () async throws -> String, session: URLSession = .shared,
                timeZone: @escaping @Sendable () -> String = { TimeZone.current.identifier }) {
        self.url = url; self.token = token; self.http = session; self.timeZone = timeZone
    }

    /// ISO 8601 dates with or without fractions; keys as the backend writes them.
    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let v = iso(s) { return v }
            throw DecodingError.dataCorruptedError(in: try dec.singleValueContainer(), debugDescription: "not ISO 8601: \(s)")
        }
        return d
    }()

    static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// 「2026-11-25T21:40:00+09:00」 in the given time zone.
    public static func isoString(_ date: Date, timeZone: String) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: timeZone) ?? .current
        return f.string(from: date)
    }

    /// A draft as a request body (same field names as the backend); `drop` leaves keys out (e.g. an id that is in
    /// the path). nil fields are left out, which the backend reads as empty.
    public static func body(_ value: some Encodable, drop: Set<String> = []) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        var o = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        for k in drop { o[k] = nil }
        return o
    }

    // MARK: reads

    public func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = [], as type: T.Type = T.self) async throws -> T {
        let data = try await call("GET", path, query: query, body: nil)
        do { return try Self.decoder.decode(T.self, from: data) }
        catch { throw CloudError.server("数据格式不对（\(path)）") }
    }

    /// The answer as it came (e.g. a file to save as is).
    public func data(_ path: String, _ query: [URLQueryItem] = []) async throws -> Data {
        try await call("GET", path, query: query, body: nil)
    }

    /// A computation on a draft the user is editing (`POST …/preview`, `…/total`): nothing is saved.
    public func compute<T: Decodable>(_ path: String, _ body: Any, as type: T.Type = T.self) async throws -> T {
        let data = try await call("POST", path, query: [], body: body, key: false)
        do { return try Self.decoder.decode(T.self, from: data) }
        catch { throw CloudError.server("数据格式不对（\(path)）") }
    }

    // MARK: writes

    @discardableResult
    public func post(_ path: String, _ body: [String: Any] = [:]) async throws -> WriteAnswer { try await write("POST", path, body) }
    @discardableResult
    public func put(_ path: String, _ body: [String: Any] = [:]) async throws -> WriteAnswer { try await write("PUT", path, body) }
    @discardableResult
    public func delete(_ path: String) async throws -> WriteAnswer { try await write("DELETE", path, nil) }

    /// The answer the write would give, nothing saved (`?dryRun=true`).
    public func dryRun(_ method: String, _ path: String, _ body: Any?) async throws -> WriteAnswer {
        try await write(method, path, body, query: [URLQueryItem(name: "dryRun", value: "true")])
    }

    public func write(_ method: String, _ path: String, _ body: Any?, query: [URLQueryItem] = []) async throws -> WriteAnswer {
        let data = try await call(method, path, query: query, body: body, key: true)
        let o = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let result = try JSONSerialization.data(withJSONObject: o["result"] ?? NSNull(), options: .fragmentsAllowed)
        return WriteAnswer(result: result, changes: try CloudOps(json: o["changes"] as? [String: Any] ?? [:]))
    }

    // MARK: transport

    func call(_ method: String, _ path: String, query: [URLQueryItem], body: Any?, key: Bool = false) async throws -> Data {
        var c = URLComponents(url: url.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query }
        var r = URLRequest(url: c.url!)
        r.httpMethod = method
        r.timeoutInterval = 30
        r.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        r.setValue(timeZone(), forHTTPHeaderField: "X-Time-Zone")
        if key { r.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key") }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body, options: .fragmentsAllowed)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await http.data(for: r) }
        catch { throw CloudError.network }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Self.error(status: status, data: data) }
        return data
    }

    static func error(status: Int, data: Data) -> CloudError {
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = o?["message"] as? String
        if status == 401 || o?["error"] as? String == "signed_out" { return .signedOut }
        if let message, [404, 409, 422].contains(status) { return .refused(message) }
        return .server(message ?? "HTTP \(status)")
    }
}

extension CloudOps {
    /// A change set as the backend writes it: `{clear, delete: [{kind, id}], upsert: [{kind, id, date, payload}]}`.
    public init(json o: [String: Any]) throws {
        self.init()
        clear = o["clear"] as? [String] ?? []
        delete = (o["delete"] as? [[String: Any]] ?? []).compactMap { d in
            (d["kind"] as? String).flatMap { k in (d["id"] as? String).map { CloudKey(kind: k, id: $0) } }
        }
        upsert = try records(o["upsert"] as? [[String: Any]] ?? [])
    }
}

/// A copy of a module's rows on the phone, patched by each write's `changes`.
public struct RowCache: Sendable {
    public private(set) var rows: [CloudKey: CloudRecord] = [:]
    public init(_ list: [CloudRecord] = []) { for r in list { rows[CloudKey(kind: r.kind, id: r.id)] = r } }
    public var all: [CloudRecord] { Array(rows.values) }

    public mutating func apply(_ ops: CloudOps) {
        if !ops.clear.isEmpty { rows = rows.filter { !ops.clear.contains($0.key.kind) } }
        for k in ops.delete { rows[k] = nil }
        for r in ops.upsert { rows[CloudKey(kind: r.kind, id: r.id)] = r }
    }
}
