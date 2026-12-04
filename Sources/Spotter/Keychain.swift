import Foundation
import Security

/// API keys live in the login Keychain, never in a file or in UserDefaults.
enum Keychain {
    private static let service = "app.spotter.Spotter"

    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    enum ReadResult: Equatable {
        case value(String)
        /// Nothing is stored under this name.
        case notFound
        /// The item exists but macOS wouldn't hand it over (access denied, prompt cancelled, keychain locked).
        case denied
    }

    /// May block while macOS shows its "allow access" prompt, so call it off the main thread.
    static func read(_ account: String) -> ReadResult {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return .notFound }
        guard status == errSecSuccess, let data = out as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty
        else { return status == errSecSuccess ? .notFound : .denied }
        return .value(value)
    }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var q = query(account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        q[kSecAttrLabel as String] = "Spotter API key"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(_ account: String) -> Bool {
        let status = SecItemDelete(query(account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
