import Foundation
import Security
import AccountDomain
import AccountClient

/// The Supabase session in the Keychain (this device only, readable after the first unlock so a relaunch in the
/// background still knows who is signed in).
final class AccountKeychain: TokenStore {
    let service: String
    init(service: String = "com.personal.prp.account") { self.service = service }
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session"]
    }

    func load() -> AccountSession? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(AccountSession.self, from: data)
    }

    func save(_ s: AccountSession) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        let update = [kSecValueData as String: data] as CFDictionary
        if SecItemUpdate(query as CFDictionary, update) == errSecItemNotFound {
            var q = query; q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    func clear() { SecItemDelete(query as CFDictionary) }
}

/// UI tests: nothing is written to the Keychain.
final class MemoryAccountStore: TokenStore {
    private var s: AccountSession?
    func load() -> AccountSession? { s }
    func save(_ s: AccountSession) { self.s = s }
    func clear() { s = nil }
}
