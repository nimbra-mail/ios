import Foundation
import Security

/// The Keychain the app and its Notification Service Extension share: the app's own access
/// group, `$(AppIdentifierPrefix)com.riangle.nimbra` (both targets' `keychain-access-groups`
/// entitlement, read from Info.plist's `NimbraKeychainGroup`). The app's items were always
/// there, so none moves.
nonisolated enum SharedKeychain {
    /// Nil in a build without the key (its default group is then the app's own).
    static let accessGroup: String? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "NimbraKeychainGroup") as? String,
              !group.isEmpty, !group.contains("$(") else { return nil }
        return group
    }()

    /// A generic password, on this device only, never synchronized.
    static func query(service: String, account: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }
}

/// Small items push keeps besides the engine's: the device's id and secret, and the
/// snapshot the extension reads. The app uses the Keychain; tests keep them in memory.
nonisolated protocol SharedSecrets: AnyObject, Sendable {
    func data(_ name: String) -> Data?
    /// Nil deletes it. Whether it was kept.
    @discardableResult
    func set(_ data: Data?, for name: String) -> Bool
}

/// `SharedSecrets` in the shared Keychain, under `com.riangle.nimbra.push`: readable after
/// the first unlock, on this device only.
nonisolated final class KeychainItems: SharedSecrets {
    static let service = "com.riangle.nimbra.push"

    private let service: String
    private let accessGroup: String?

    init(service: String = KeychainItems.service, accessGroup: String? = SharedKeychain.accessGroup) {
        self.service = service
        self.accessGroup = accessGroup
    }

    func data(_ name: String) -> Data? {
        var query = SharedKeychain.query(service: service, account: name, accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    func set(_ data: Data?, for name: String) -> Bool {
        let query = SharedKeychain.query(service: service, account: name, accessGroup: accessGroup)
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        switch SecItemUpdate(query as CFDictionary, attributes as CFDictionary) {
        case errSecSuccess: return true
        case errSecItemNotFound: return SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
        default: return false
        }
    }
}
