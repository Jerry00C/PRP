import Foundation
import AccountDomain

/// Where the session is kept (the App uses the Keychain).
public protocol TokenStore: AnyObject {
    func load() -> AccountSession?
    func save(_ s: AccountSession)
    func clear()
}

/// What the App needs from the account backend. `SupabaseAccount` is the real one, `FakeAccount` the UI-test one.
public protocol AccountService: AnyObject {
    var session: AccountSession? { get }
    func signIn(email: String, password: String) async throws -> AccountSession
    func register(_ form: RegisterForm) async throws -> AccountSession
    func setName(_ name: String) async throws
    func signOut() async
    func deleteAccount() async throws
    /// A valid access token for data calls (refreshed when needed).
    func accessToken() async throws -> String
}

/// Supabase Auth over REST:
/// - `POST /auth/v1/token?grant_type=password | refresh_token`, `POST /auth/v1/logout`
/// - `POST /functions/v1/register` (invite code check + create user), `POST /functions/v1/delete-account`
/// - `GET / PATCH /rest/v1/profiles` (own row only, RLS)
public final class SupabaseAccount: AccountService {
    private let config: AccountConfig?
    private let store: TokenStore
    private let http: URLSession
    private let now: () -> Date
    public private(set) var session: AccountSession?

    public init(config: AccountConfig?, store: TokenStore, session: URLSession = .shared, now: @escaping () -> Date = Date.init) {
        self.config = config; self.store = store; self.http = session; self.now = now
        self.session = store.load()
    }

    // MARK: public

    public func signIn(email: String, password: String) async throws -> AccountSession {
        let body = ["email": AccountRules.email(email), "password": password]
        let data = try await send("POST", "/auth/v1/token?grant_type=password", json: body, token: nil, kind: .login)
        var s = try decodeSession(data, name: nil)
        s.name = try? await readName(s)
        keep(s)
        return s
    }

    public func register(_ f: RegisterForm) async throws -> AccountSession {
        let body = ["code": AccountRules.normalizeCode(f.code), "name": AccountRules.name(f.name),
                    "email": AccountRules.email(f.email), "password": f.password]
        _ = try await send("POST", "/functions/v1/register", json: body, token: nil, kind: .register)
        return try await signIn(email: f.email, password: f.password)
    }

    public func setName(_ raw: String) async throws {
        let name = AccountRules.name(raw)
        let s = try await fresh()
        _ = try await send("PATCH", "/rest/v1/profiles?id=eq.\(s.userId)", json: ["name": name], token: s.accessToken, kind: .other,
                           extra: ["Prefer": "return=minimal"])
        var n = s; n.name = name; keep(n)
    }

    public func signOut() async {
        if let s = session { _ = try? await send("POST", "/auth/v1/logout", json: [String: String](), token: s.accessToken, kind: .other) }
        session = nil; store.clear()
    }

    public func deleteAccount() async throws {
        let s = try await fresh()
        _ = try await send("POST", "/functions/v1/delete-account", json: [String: String](), token: s.accessToken, kind: .other)
        session = nil; store.clear()
    }

    // MARK: session

    /// A session whose access token is good for at least another minute; refreshes it if not. A refresh the server
    /// rejects signs out; one that fails for lack of network keeps the session (the App works offline).
    func fresh() async throws -> AccountSession {
        // calls at the same time share one refresh (a refresh token works only once)
        enum Next { case signedOut, ready(AccountSession), wait(Task<AccountSession, Error>) }
        let next: Next = lock.withLock {
            if let r = refreshing { return .wait(r) }
            guard let s = session else { return .signedOut }
            if s.expiresAt.timeIntervalSince(now()) > 60 { return .ready(s) }
            let t = Task { try await self.refresh(s) }
            refreshing = t
            return .wait(t)
        }
        let task: Task<AccountSession, Error>
        switch next {
        case .signedOut: throw AccountError.signedOut
        case .ready(let s): return s
        case .wait(let t): task = t
        }
        defer { lock.withLock { if refreshing == task { refreshing = nil } } }
        return try await task.value
    }

    private func refresh(_ s: AccountSession) async throws -> AccountSession {
        do {
            let data = try await send("POST", "/auth/v1/token?grant_type=refresh_token", json: ["refresh_token": s.refreshToken],
                                      token: nil, kind: .refresh)
            let n = try decodeSession(data, name: s.name)
            keep(n)
            return n
        } catch AccountError.signedOut {
            session = nil; store.clear()
            throw AccountError.signedOut
        }
    }

    private func keep(_ s: AccountSession) { session = s; store.save(s) }
    private var refreshing: Task<AccountSession, Error>?
    private let lock = NSLock()

    public func accessToken() async throws -> String { try await fresh().accessToken }

    private func readName(_ s: AccountSession) async throws -> String? {
        let data = try await send("GET", "/rest/v1/profiles?select=name&id=eq.\(s.userId)", json: nil as [String: String]?,
                                  token: s.accessToken, kind: .other)
        struct Row: Decodable { var name: String? }
        return try JSONDecoder().decode([Row].self, from: data).first?.name
    }

    private func decodeSession(_ data: Data, name: String?) throws -> AccountSession {
        struct User: Decodable { var id: String; var email: String? }
        struct Token: Decodable { var access_token: String; var refresh_token: String; var expires_in: Double; var user: User }
        guard let t = try? JSONDecoder().decode(Token.self, from: data) else { throw AccountError.server("登录返回的数据不对") }
        return AccountSession(accessToken: t.access_token, refreshToken: t.refresh_token, expiresAt: now().addingTimeInterval(t.expires_in),
                              userId: t.user.id, email: t.user.email ?? "", name: name)
    }

    // MARK: HTTP

    enum Kind { case login, refresh, register, other }

    private func send<B: Encodable>(_ method: String, _ path: String, json: B?, token: String?, kind: Kind,
                                    extra: [String: String] = [:]) async throws -> Data {
        guard let config else { throw AccountError.notConfigured }
        guard let url = URL(string: config.url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) else {
            throw AccountError.notConfigured
        }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 20
        r.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        r.setValue("Bearer \(token ?? config.anonKey)", forHTTPHeaderField: "Authorization")
        for (k, v) in extra { r.setValue(v, forHTTPHeaderField: k) }
        if let json {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(json)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await http.data(for: r) }
        catch { throw AccountError.network }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return data }
        throw Self.error(status: status, data: data, kind: kind)
    }

    static func error(status: Int, data: Data, kind: Kind) -> AccountError {
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (o["error_code"] as? String) ?? (o["error"] as? String) ?? ""
        let text = (o["msg"] as? String) ?? (o["error_description"] as? String) ?? (o["message"] as? String) ?? (o["error"] as? String) ?? ""
        if status == 429 { return .tooMany }
        switch kind {
        case .login where status == 400 || status == 401:
            return code == "invalid_grant" || code == "invalid_credentials" ? .wrongCredentials : .server(text)
        case .refresh where status == 400 || status == 401 || status == 403:
            return .signedOut
        case .register:
            switch code {
            case "invalid_code": return .invalidCode
            case "email_taken": return .emailTaken
            case "weak_password": return .weakPassword
            default: return .server(text)
            }
        default:
            if status == 401 { return .signedOut }
            return .server(text)
        }
    }
}
