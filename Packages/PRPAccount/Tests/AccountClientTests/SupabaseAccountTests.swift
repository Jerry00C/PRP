import XCTest
import AccountDomain
@testable import AccountClient

/// The Supabase calls the App makes (Auth REST, the register / delete-account Edge Functions, the profiles table),
/// checked against a stubbed URLSession.
final class SupabaseAccountTests: XCTestCase {
    let config = AccountConfig(url: URL(string: "https://proj.supabase.co")!, anonKey: "anon-key")
    var store: MemoryTokenStore!
    var now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() { Stub.reset(); store = MemoryTokenStore() }

    func make() -> SupabaseAccount {
        let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Stub.self]
        return SupabaseAccount(config: config, store: store, session: URLSession(configuration: c), now: { [unowned self] in self.now })
    }

    static func tokenJSON(access: String = "acc1", refresh: String = "ref1", expiresIn: Int = 3600) -> String {
        #"{"access_token":"\#(access)","refresh_token":"\#(refresh)","expires_in":\#(expiresIn),"token_type":"bearer","user":{"id":"u1","email":"lin@example.com"}}"#
    }

    // MARK: login

    func testSignInStoresTheSessionAndReadsTheName() async throws {
        Stub.queue = [(200, Self.tokenJSON()), (200, #"[{"name":"小林"}]"#)]
        let a = make()
        let s = try await a.signIn(email: " Lin@Example.com ", password: "12345678")
        XCTAssertEqual(s.userId, "u1"); XCTAssertEqual(s.name, "小林")
        XCTAssertEqual(s.expiresAt, now.addingTimeInterval(3600))
        XCTAssertEqual(store.saved, s)
        XCTAssertEqual(a.session, s)

        let r = Stub.requests[0]
        XCTAssertEqual(r.url?.absoluteString, "https://proj.supabase.co/auth/v1/token?grant_type=password")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.value(forHTTPHeaderField: "apikey"), "anon-key")
        XCTAssertEqual(Stub.json(0)?["email"] as? String, "lin@example.com")
        XCTAssertEqual(Stub.json(0)?["password"] as? String, "12345678")

        let p = Stub.requests[1]
        XCTAssertEqual(p.url?.absoluteString, "https://proj.supabase.co/rest/v1/profiles?select=name&id=eq.u1")
        XCTAssertEqual(p.value(forHTTPHeaderField: "Authorization"), "Bearer acc1")
    }

    func testSignInErrors() async {
        let cases: [(Int, String, AccountError)] = [
            (400, #"{"error":"invalid_grant","error_description":"Invalid login credentials"}"#, .wrongCredentials),
            (400, #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#, .wrongCredentials),
            (429, #"{"msg":"rate limit"}"#, .tooMany),
            (500, #"{"msg":"boom"}"#, .server("boom")),
        ]
        for (status, body, want) in cases {
            Stub.reset(); Stub.queue = [(status, body)]
            do { _ = try await make().signIn(email: "a@b.co", password: "x"); XCTFail("no error") }
            catch { XCTAssertEqual(error as? AccountError, want, body) }
        }
        Stub.reset(); Stub.failWith = URLError(.notConnectedToInternet)
        do { _ = try await make().signIn(email: "a@b.co", password: "x"); XCTFail("no error") }
        catch { XCTAssertEqual(error as? AccountError, .network) }
        XCTAssertNil(store.saved)
    }

    func testTheNameIsOptionalAtSignIn() async throws {
        Stub.queue = [(200, Self.tokenJSON()), (500, "{}")]
        let s = try await make().signIn(email: "a@b.co", password: "12345678")
        XCTAssertNil(s.name)                                                  // profile failure does not block login
    }

    func testNotConfigured() async {
        let a = SupabaseAccount(config: nil, store: store)
        do { _ = try await a.signIn(email: "a@b.co", password: "x"); XCTFail() }
        catch { XCTAssertEqual(error as? AccountError, .notConfigured) }
    }

    // MARK: register

    func testRegisterCallsTheFunctionThenSignsIn() async throws {
        Stub.queue = [(200, #"{"ok":true}"#), (200, Self.tokenJSON()), (200, #"[{"name":"小林"}]"#)]
        let f = RegisterForm(code: "prp 7k3q m9", name: " 小林 ", email: "Lin@example.com", password: "12345678", confirm: "12345678")
        let s = try await make().register(f)
        XCTAssertEqual(s.name, "小林")
        let r = Stub.requests[0]
        XCTAssertEqual(r.url?.absoluteString, "https://proj.supabase.co/functions/v1/register")
        XCTAssertEqual(r.value(forHTTPHeaderField: "apikey"), "anon-key")
        let body = Stub.json(0)
        XCTAssertEqual(body?["code"] as? String, "PRP-7K3Q-M9")
        XCTAssertEqual(body?["name"] as? String, "小林")
        XCTAssertEqual(body?["email"] as? String, "lin@example.com")
        XCTAssertEqual(body?["password"] as? String, "12345678")
        XCTAssertNil(body?["confirm"])
        XCTAssertEqual(Stub.requests[1].url?.path, "/auth/v1/token")
    }

    func testRegisterErrors() async {
        let f = RegisterForm(code: "PRP-7K3Q-M9", name: "小林", email: "lin@example.com", password: "12345678", confirm: "12345678")
        for (body, want) in [("invalid_code", AccountError.invalidCode), ("email_taken", .emailTaken), ("weak_password", .weakPassword)] {
            Stub.reset(); Stub.queue = [(400, #"{"error":"\#(body)"}"#)]
            do { _ = try await make().register(f); XCTFail() } catch { XCTAssertEqual(error as? AccountError, want) }
            XCTAssertEqual(Stub.requests.count, 1)
        }
    }

    // MARK: session

    func testSessionSurvivesRelaunchWithoutNetwork() {
        let s = AccountSession(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(-10), userId: "u1",
                               email: "lin@example.com", name: "小林")
        store.saved = s
        XCTAssertEqual(make().session, s)                                     // signed in even if the token is old
        XCTAssertTrue(Stub.requests.isEmpty)
    }

    func testAnExpiredTokenIsRefreshedBeforeACall() async throws {
        store.saved = AccountSession(accessToken: "old", refreshToken: "r0", expiresAt: now.addingTimeInterval(30), userId: "u1",
                                     email: "lin@example.com", name: "小林")
        Stub.queue = [(200, Self.tokenJSON(access: "new", refresh: "r1")), (204, "")]
        let a = make()
        try await a.setName(" Jerry ")
        XCTAssertEqual(Stub.requests[0].url?.absoluteString, "https://proj.supabase.co/auth/v1/token?grant_type=refresh_token")
        XCTAssertEqual(Stub.json(0)?["refresh_token"] as? String, "r0")
        let p = Stub.requests[1]
        XCTAssertEqual(p.httpMethod, "PATCH")
        XCTAssertEqual(p.url?.absoluteString, "https://proj.supabase.co/rest/v1/profiles?id=eq.u1")
        XCTAssertEqual(p.value(forHTTPHeaderField: "Authorization"), "Bearer new")
        XCTAssertEqual(Stub.json(1)?["name"] as? String, "Jerry")
        XCTAssertEqual(a.session?.name, "Jerry")
        XCTAssertEqual(store.saved?.refreshToken, "r1")
        XCTAssertEqual(store.saved?.name, "Jerry")                          // name kept through the refresh
    }

    func testAccessTokenRefreshesOnceForParallelCalls() async throws {
        store.saved = AccountSession(accessToken: "old", refreshToken: "r0", expiresAt: now, userId: "u1", email: "e", name: nil)
        Stub.queue = [(200, Self.tokenJSON(access: "new", refresh: "r1"))]
        let a = make()
        async let x = a.accessToken()
        async let y = a.accessToken()
        let (t1, t2) = try await (x, y)
        XCTAssertEqual([t1, t2], ["new", "new"])
        XCTAssertEqual(Stub.requests.count, 1)                              // a refresh token works only once
        let still = try await a.accessToken()
        XCTAssertEqual(still, "new"); XCTAssertEqual(Stub.requests.count, 1)
    }

    func testAccessTokenSignedOut() async {
        do { _ = try await make().accessToken(); XCTFail() } catch { XCTAssertEqual(error as? AccountError, .signedOut) }
    }

    func testARejectedRefreshSignsOut() async {
        store.saved = AccountSession(accessToken: "old", refreshToken: "r0", expiresAt: now, userId: "u1", email: "e", name: nil)
        Stub.queue = [(400, #"{"error":"invalid_grant","error_description":"Invalid Refresh Token"}"#)]
        let a = make()
        do { try await a.setName("x"); XCTFail() } catch { XCTAssertEqual(error as? AccountError, .signedOut) }
        XCTAssertNil(a.session); XCTAssertNil(store.saved)
    }

    func testRefreshWithoutNetworkKeepsTheSession() async {
        store.saved = AccountSession(accessToken: "old", refreshToken: "r0", expiresAt: now, userId: "u1", email: "e", name: nil)
        Stub.failWith = URLError(.notConnectedToInternet)
        let a = make()
        do { try await a.setName("x"); XCTFail() } catch { XCTAssertEqual(error as? AccountError, .network) }
        XCTAssertNotNil(a.session); XCTAssertNotNil(store.saved)
    }

    func testSignOutClearsEvenWhenOffline() async {
        store.saved = AccountSession(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(999), userId: "u1", email: "e", name: nil)
        Stub.failWith = URLError(.notConnectedToInternet)
        let a = make()
        await a.signOut()
        XCTAssertNil(a.session); XCTAssertNil(store.saved)
        XCTAssertEqual(Stub.requests.first?.url?.absoluteString, "https://proj.supabase.co/auth/v1/logout")
        XCTAssertEqual(Stub.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer a")
    }

    func testDeleteAccount() async throws {
        store.saved = AccountSession(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(999), userId: "u1", email: "e", name: nil)
        Stub.queue = [(200, #"{"ok":true}"#)]
        let a = make()
        try await a.deleteAccount()
        XCTAssertEqual(Stub.requests[0].url?.absoluteString, "https://proj.supabase.co/functions/v1/delete-account")
        XCTAssertEqual(Stub.requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer a")
        XCTAssertNil(a.session); XCTAssertNil(store.saved)
    }

    func testDeleteAccountFailureKeepsTheSession() async {
        store.saved = AccountSession(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(999), userId: "u1", email: "e", name: nil)
        Stub.queue = [(500, #"{"error":"boom"}"#)]
        let a = make()
        do { try await a.deleteAccount(); XCTFail() } catch { XCTAssertEqual(error as? AccountError, .server("boom")) }
        XCTAssertNotNil(a.session)
    }

    // MARK: fake (UI tests)

    func testFakeAccount() async throws {
        let f = FakeAccount(store: store, codes: ["PRP-TEST-01"])
        do { _ = try await f.signIn(email: "lin@example.com", password: "12345678"); XCTFail() }
        catch { XCTAssertEqual(error as? AccountError, .wrongCredentials) }
        let form = RegisterForm(code: "prp test 01", name: "小林", email: "lin@example.com", password: "12345678", confirm: "12345678")
        let s = try await f.register(form)
        XCTAssertEqual(s.name, "小林")
        do { _ = try await f.register(form); XCTFail() } catch { XCTAssertEqual(error as? AccountError, .invalidCode) }
        await f.signOut(); XCTAssertNil(f.session)
        _ = try await f.signIn(email: "LIN@example.com", password: "12345678")
        XCTAssertEqual(f.session?.name, "小林")
        try await f.deleteAccount()
        do { _ = try await f.signIn(email: "lin@example.com", password: "12345678"); XCTFail() }
        catch { XCTAssertEqual(error as? AccountError, .wrongCredentials) }
    }
}

final class MemoryTokenStore: TokenStore {
    var saved: AccountSession?
    func load() -> AccountSession? { saved }
    func save(_ s: AccountSession) { saved = s }
    func clear() { saved = nil }
}

/// Answers requests in order from `queue`; records what was sent.
final class Stub: URLProtocol {
    nonisolated(unsafe) static var queue: [(Int, String)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var bodies: [Data] = []
    nonisolated(unsafe) static var failWith: Error?

    static func reset() { queue = []; requests = []; bodies = []; failWith = nil }
    static func json(_ i: Int) -> [String: Any]? {
        guard i < bodies.count else { return nil }
        return (try? JSONSerialization.jsonObject(with: bodies[i])) as? [String: Any]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Stub.requests.append(request)
        var body = Data()
        if let d = request.httpBody { body = d }
        else if let s = request.httpBodyStream {
            s.open(); defer { s.close() }
            var buf = [UInt8](repeating: 0, count: 4096)
            while s.hasBytesAvailable { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; body.append(buf, count: n) }
        }
        Stub.bodies.append(body)
        if let e = Stub.failWith { client?.urlProtocol(self, didFailWithError: e); return }
        let (status, text) = Stub.queue.isEmpty ? (500, #"{"msg":"no stub"}"#) : Stub.queue.removeFirst()
        let r = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
