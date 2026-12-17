import Foundation
import Security

/// Storage for small secrets, such as tokens real providers may need later.
///
/// Secrets never go to UserDefaults.
protocol SecureStore: Sendable {
    func data(for key: String) throws -> Data?
    func contains(_ key: String) throws -> Bool
    func setData(_ data: Data, for key: String) throws
    func removeData(for key: String) throws
}

extension SecureStore {
    func contains(_ key: String) throws -> Bool { try data(for: key) != nil }
}

/// `SecureStore` backed by generic-password items in the user's login keychain.
struct KeychainStore: SecureStore {
    enum KeychainError: Error, Equatable {
        case unexpectedStatus(OSStatus)
    }

    let service: String

    init(service: String = "com.usagenow.UsageNow") {
        self.service = service
    }

    /// Settings checks existence only. No password bytes are requested.
    func contains(_ key: String) throws -> Bool {
        var query = baseQuery(for: key)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        switch status {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: throw KeychainError.unexpectedStatus(status)
        }
    }

    func data(for key: String) throws -> Data? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw KeychainError.unexpectedStatus(status)
        }
    }

    func setData(_ data: Data, for key: String) throws {
        let query = baseQuery(for: key)
        let attributes = [kSecValueData as String: data]

        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }

    func removeData(for key: String) throws {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }
}
