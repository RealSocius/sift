import Foundation
import Security

/// The user's Anthropic API key, kept in the keychain and nowhere else.
enum APIKey {
    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "dev.sift.Sift.anthropic",
        kSecAttrAccount: "api-key",
    ]

    static func read() -> String? {
        var query = item
        query[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// Doesn't read the key, so macOS never asks for permission.
    static var isSaved: Bool {
        SecItemCopyMatching(item as CFDictionary, nil) == errSecSuccess
    }

    static func save(_ key: String) throws {
        try remove()
        var new = item
        new[kSecValueData] = Data(key.utf8)
        new[kSecAttrLabel] = "Sift: Anthropic API key"
        try check(SecItemAdd(new as CFDictionary, nil))
    }

    static func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        guard status != errSecSuccess else { return }
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
            NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)",
        ])
    }
}
