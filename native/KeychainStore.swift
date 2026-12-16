import Foundation
import Security

/// Minimal Keychain wrapper. Used ONLY for session cookies (one blob per
/// account). Passwords are never written here or anywhere else.
enum KeychainStore {

    private static let service = "com.museaccounts.app.cookies"

    @discardableResult
    static func save(_ data: Data, forKey key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func load(forKey key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    static func delete(forKey key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    // MARK: - Per-account cookies

    static func cookiesKey(for accountID: UUID) -> String {
        "cookies-\(accountID.uuidString)"
    }

    static func saveCookies(_ cookies: [StoredCookie], for accountID: UUID) -> Bool {
        guard let data = try? JSONEncoder().encode(cookies) else { return false }
        return save(data, forKey: cookiesKey(for: accountID))
    }

    static func loadCookies(for accountID: UUID) -> [StoredCookie] {
        guard let data = load(forKey: cookiesKey(for: accountID)),
              let cookies = try? JSONDecoder().decode([StoredCookie].self, from: data)
        else { return [] }
        return cookies
    }

    @discardableResult
    static func deleteCookies(for accountID: UUID) -> Bool {
        delete(forKey: cookiesKey(for: accountID))
    }
}
