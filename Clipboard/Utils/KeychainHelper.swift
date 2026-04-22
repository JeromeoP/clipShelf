import Foundation
import Security

/// Helper for secure Keychain storage
/// Persists across app deletions when using same developer certificate
final class KeychainHelper: @unchecked Sendable {
    static let shared = KeychainHelper()
    
    private init() {}
    
    private let legacyService = "com.yourapp.clipboard"
    private var service: String {
        Bundle.main.bundleIdentifier ?? "Jerome.Clipboard"
    }
    
    // MARK: - Generic Keychain Operations
    
    func save(_ data: Data, forKey key: String) -> Bool {
        // Delete any existing item
        delete(key)
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }
    
    func load(forKey key: String) -> Data? {
        if let data = load(forKey: key, service: service) {
            return data
        }

        guard let legacyData = load(forKey: key, service: legacyService) else {
            return nil
        }

        // One-time migration path from old placeholder service name.
        _ = save(legacyData, forKey: key)
        delete(key, service: legacyService)
        return legacyData
    }
    
    func delete(_ key: String) {
        delete(key, service: service)
        delete(key, service: legacyService)
    }

    private func load(forKey key: String, service: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private func delete(_ key: String, service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        SecItemDelete(query as CFDictionary)
    }
    
    // MARK: - Convenience Methods
    
    func saveString(_ string: String, forKey key: String) -> Bool {
        guard let data = string.data(using: .utf8) else { return false }
        return save(data, forKey: key)
    }
    
    func loadString(forKey key: String) -> String? {
        guard let data = load(forKey: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    
    func saveDate(_ date: Date, forKey key: String) -> Bool {
        let data = date.timeIntervalSince1970.description.data(using: .utf8)!
        return save(data, forKey: key)
    }
    
    func loadDate(forKey key: String) -> Date? {
        guard let data = load(forKey: key),
              let string = String(data: data, encoding: .utf8),
              let timeInterval = TimeInterval(string) else { return nil }
        return Date(timeIntervalSince1970: timeInterval)
    }
    
    func saveBool(_ value: Bool, forKey key: String) -> Bool {
        let data = (value ? "true" : "false").data(using: .utf8)!
        return save(data, forKey: key)
    }
    
    func loadBool(forKey key: String) -> Bool? {
        guard let data = load(forKey: key),
              let string = String(data: data, encoding: .utf8) else { return nil }
        return string == "true"
    }
}

