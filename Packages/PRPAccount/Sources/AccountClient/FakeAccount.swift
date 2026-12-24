import Foundation
import AccountDomain

/// An in-memory account backend for UI tests and previews: the same rules as the server (one-use codes, unique
/// emails, 8-character passwords), nothing leaves the device.
public final class FakeAccount: AccountService {
    private struct User { var id: String; var email: String; var password: String; var name: String }
    private let store: TokenStore
    private var codes: Set<String>
    private var users: [User] = []
    public private(set) var session: AccountSession?

    public init(store: TokenStore, codes: Set<String>, signedInAs name: String? = nil) {
        self.store = store
        self.codes = Set(codes.map(AccountRules.normalizeCode))
        if let name {
            users = [User(id: "u0", email: "me@example.com", password: "12345678", name: name)]
            let s = Self.session(users[0]); store.save(s)
        }
        session = store.load()
    }

    private static func session(_ u: User) -> AccountSession {
        AccountSession(accessToken: "fake", refreshToken: "fake", expiresAt: .distantFuture, userId: u.id, email: u.email, name: u.name)
    }

    public func signIn(email: String, password: String) async throws -> AccountSession {
        guard let u = users.first(where: { $0.email == AccountRules.email(email) && $0.password == password }) else {
            throw AccountError.wrongCredentials
        }
        let s = Self.session(u); session = s; store.save(s)
        return s
    }

    public func register(_ f: RegisterForm) async throws -> AccountSession {
        let code = AccountRules.normalizeCode(f.code), email = AccountRules.email(f.email)
        guard codes.contains(code) else { throw AccountError.invalidCode }
        guard !users.contains(where: { $0.email == email }) else { throw AccountError.emailTaken }
        guard f.password.count >= AccountRules.minPassword else { throw AccountError.weakPassword }
        codes.remove(code)
        users.append(User(id: "u\(users.count + 1)", email: email, password: f.password, name: AccountRules.name(f.name)))
        return try await signIn(email: email, password: f.password)
    }

    public func setName(_ name: String) async throws {
        guard var s = session, let i = users.firstIndex(where: { $0.id == s.userId }) else { throw AccountError.signedOut }
        users[i].name = AccountRules.name(name); s.name = users[i].name; session = s; store.save(s)
    }

    public func signOut() async { session = nil; store.clear() }

    public func accessToken() async throws -> String {
        guard let s = session else { throw AccountError.signedOut }
        return s.accessToken
    }

    public func deleteAccount() async throws {
        guard let s = session else { throw AccountError.signedOut }
        users.removeAll { $0.id == s.userId }
        session = nil; store.clear()
    }
}
