import Foundation

// 账号 (docs/mocks/PRP_UI_Mock_v8_Auth.html, 2026-12-18): email + password via Supabase Auth; register needs a
// one-person invite code (checked on the server); no password reset or change in the App (the admin page does it).

/// The signed-in user as kept in the Keychain. The App counts as signed in while this exists, also offline.
public struct AccountSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var userId: String
    public var email: String
    /// From `profiles.name`; nil until it has been read once.
    public var name: String?
    public init(accessToken: String, refreshToken: String, expiresAt: Date, userId: String, email: String, name: String?) {
        self.accessToken = accessToken; self.refreshToken = refreshToken; self.expiresAt = expiresAt
        self.userId = userId; self.email = email; self.name = name
    }
}

public struct AccountConfig: Equatable, Sendable {
    public var url: URL
    public var anonKey: String
    public init(url: URL, anonKey: String) { self.url = url; self.anonKey = anonKey }
}

public struct RegisterForm: Equatable, Sendable {
    public var code: String
    public var name: String
    public var email: String
    public var password: String
    public var confirm: String
    public init(code: String = "", name: String = "", email: String = "", password: String = "", confirm: String = "") {
        self.code = code; self.name = name; self.email = email; self.password = password; self.confirm = confirm
    }
    public enum Field: Hashable, Sendable { case code, name, email, password, confirm }
}

public enum AccountError: Error, Equatable, Sendable {
    case wrongCredentials, network, tooMany, invalidCode, emailTaken, weakPassword, signedOut, notConfigured
    case server(String)

    public var message: String {
        switch self {
        case .wrongCredentials: "邮箱或密码不对"
        case .network: "没有网络，连上后再试"
        case .tooMany: "尝试太多次，请稍后再试"
        case .invalidCode: "邀请码不对或已经用过了"
        case .emailTaken: "这个邮箱已经注册过了，直接登录"
        case .weakPassword: "密码至少 8 位"
        case .signedOut: "登录已失效，请重新登录"
        case .notConfigured: "App 还没有连上服务器（缺少 Supabase 设置）"
        case .server(let m): m.isEmpty ? "服务器出错了，稍后再试" : "服务器出错了：\(m)"
        }
    }
}

public enum AccountRules {
    public static let minPassword = 8
    public static let maxName = 20

    public static func email(_ raw: String) -> String { raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    public static func name(_ raw: String) -> String { raw.trimmingCharacters(in: .whitespacesAndNewlines) }

    public static func canLogin(email e: String, password: String) -> Bool { !email(e).isEmpty && !password.isEmpty }

    /// 「PRP-XXXX-XX」: case and spaces / dashes do not matter, the PRP prefix may be left out. Anything else is sent as
    /// typed (upper case, no spaces) and the server says it is wrong.
    public static func normalizeCode(_ raw: String) -> String {
        let s = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        let body = s.hasPrefix("PRP") && s.count == 9 ? String(s.dropFirst(3)) : s
        guard body.count == 6 else { return s }
        return "PRP-\(body.prefix(4))-\(body.suffix(2))"
    }

    public static func isEmail(_ s: String) -> Bool {
        let parts = s.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasPrefix(".")
            && !parts[1].hasSuffix(".") && !s.contains(" ")
    }

    public static func nameError(_ raw: String) -> String? {
        let n = name(raw)
        if n.isEmpty { return "填写名字" }
        if n.count > maxName { return "名字最多 \(maxName) 个字" }
        return nil
    }

    public static func registerErrors(_ f: RegisterForm) -> [RegisterForm.Field: String] {
        var e: [RegisterForm.Field: String] = [:]
        if normalizeCode(f.code).isEmpty { e[.code] = "填写邀请码" }
        if let n = nameError(f.name) { e[.name] = n }
        let m = email(f.email)
        if m.isEmpty { e[.email] = "填写邮箱" } else if !isEmail(m) { e[.email] = "邮箱格式不对" }
        if f.password.count < minPassword { e[.password] = "密码至少 \(minPassword) 位" }
        if f.confirm != f.password { e[.confirm] = "两次密码不一样" }
        return e
    }

    public static func canRegister(_ f: RegisterForm) -> Bool { registerErrors(f).isEmpty }

    /// 删除账号 asks for the word 「删除」.
    public static func canDelete(confirmation: String) -> Bool { confirmation.trimmingCharacters(in: .whitespaces) == "删除" }
}
