import Foundation
import Security

/// Stores API keys in the Keychain.
///
/// A sideloaded build can be signed without the entitlement the Keychain needs;
/// in that case the key is kept in a protected file inside the app container
/// so the app stays usable.
enum SecretStore {
    private static let service = "com.atelieria.app.secrets"
    static var inMemoryOnly = false
    private static var memory: [String: String] = [:]

    static func read(_ account: String) -> String {
        if inMemoryOnly { return memory[account] ?? "" }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data, let value = String(data: data, encoding: .utf8) {
            return value
        }
        return fallbackValues()[account] ?? ""
    }

    static func write(_ value: String, account: String) {
        if inMemoryOnly {
            memory[account] = value
            return
        }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)

        var fallback = fallbackValues()
        if value.isEmpty {
            fallback[account] = nil
            saveFallback(fallback)
            return
        }
        var attributes = base
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess {
            fallback[account] = nil
        } else {
            fallback[account] = value
        }
        saveFallback(fallback)
    }

    private static var fallbackURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Atelier", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("secrets.plist")
    }

    private static func fallbackValues() -> [String: String] {
        guard let data = try? Data(contentsOf: fallbackURL),
              let values = try? PropertyListDecoder().decode([String: String].self, from: data) else { return [:] }
        return values
    }

    private static func saveFallback(_ values: [String: String]) {
        if values.isEmpty {
            try? FileManager.default.removeItem(at: fallbackURL)
            return
        }
        guard let data = try? PropertyListEncoder().encode(values) else { return }
        try? data.write(to: fallbackURL, options: [.atomic, .completeFileProtection])
    }
}
