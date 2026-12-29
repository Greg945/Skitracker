import Foundation
import Security

/// Der eigene Gemini-Schlüssel im Schlüsselbund, nur auf diesem iPhone. Kommt nie in Backup, Protokoll oder Clip.
nonisolated enum CoachKeychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "skitracker.coach",
        kSecAttrAccount as String: "gemini",
    ]

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// nil oder leer löscht.
    @discardableResult
    static func write(_ key: String?) -> Bool {
        SecItemDelete(query as CFDictionary)
        let value = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty else { return true }
        var q = query
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
