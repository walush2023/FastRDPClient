import Foundation
import Security

/// Passwords live in the login Keychain, keyed by connection id. They never touch the JSON file.
enum Keychain {
    static let service = "FastRDPClient"
    /// Service name used before the app was renamed from MacRDP. Found passwords move to `service`.
    static let legacyService = "MacRDP"

    static func password(account: String) -> String? {
        if let p = read(service: service, account: account) { return p }
        guard let old = read(service: legacyService, account: account) else { return nil }
        setPassword(old, account: account)
        deleteItem(service: legacyService, account: account)
        return old
    }

    /// Whether a password is stored, without reading it (reading the secret is what triggers the
    /// "Fast RDP Client wants to use your confidential information" prompt).
    static func hasPassword(account: String) -> Bool {
        [service, legacyService].contains { svc in
            let q: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account,
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
        }
    }

    static func setPassword(_ password: String, account: String) {
        let data = Data(password.utf8)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func delete(account: String) {
        deleteItem(service: service, account: account)
        deleteItem(service: legacyService, account: account)
    }

    static func gatewayAccount(_ c: Connection) -> String { c.keychainAccount + ".gateway" }

    private static func read(service: String, account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteItem(service: String, account: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
    }
}
