import Foundation
import Security

struct KeychainService {
    private static let service = "com.pocketbooks.reader.vault"

    enum Key: String {
        case masterKey = "vault_master_key"
        case pinHash = "vault_pin_hash"
        case pinSalt = "vault_pin_salt"
        case decoyMasterKey = "vault_decoy_master_key"
        case decoyPinHash = "vault_decoy_pin_hash"
        case decoyPinSalt = "vault_decoy_pin_salt"
        case recoveryHash = "vault_recovery_hash"
        case recoverySalt = "vault_recovery_salt"
        case secretSearchCode = "vault_secret_search_code"
    }

    @discardableResult
    static func save(_ data: Data, for key: Key) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func load(for key: Key) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    static func delete(for key: Key) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func deleteAll() {
        let allKeys: [Key] = [
            .masterKey, .pinHash, .pinSalt,
            .decoyMasterKey, .decoyPinHash, .decoyPinSalt,
            .recoveryHash, .recoverySalt, .secretSearchCode
        ]
        for key in allKeys {
            delete(for: key)
        }
    }
}
