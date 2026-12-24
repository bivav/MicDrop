import Foundation
import Security

public protocol SecretStore: Sendable {
    func read() throws -> String?
    func write(_ value: String) throws
    func delete() throws
}

public enum KeychainError: Error, Equatable {
    case unexpectedStatus(OSStatus)
}

public struct KeychainStore: SecretStore {
    public let service: String
    public let account: String
    public let accessGroup: String?

    public init(service: String = "com.bivav.dictation",
                account: String = "openai-api-key",
                accessGroup: String?) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
    }

    /// Reads the access group from Info.plist key "KeychainAccessGroup"; nil if absent.
    public static func shared() -> KeychainStore {
        let group = Bundle.main.object(forInfoDictionaryKey: "KeychainAccessGroup") as? String
        return KeychainStore(accessGroup: group?.isEmpty == false ? group : nil)
    }

    public func read() throws -> String? {
        var query = Self.baseQuery(service: service, account: account, accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func write(_ value: String) throws {
        let base = Self.baseQuery(service: service, account: account, accessGroup: accessGroup)
        let update = Self.updateAttributes(value: value)
        let status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            let attrs = Self.addAttributes(value: value, service: service, account: account, accessGroup: accessGroup)
            let addStatus = SecItemAdd(attrs as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(addStatus) }
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func delete() throws {
        let query = Self.baseQuery(service: service, account: account, accessGroup: accessGroup)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    static func baseQuery(service: String, account: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
        #if os(iOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    /// Attributes for `SecItemUpdate`: also (re)applies the accessibility class, so an item stored under an older
    /// policy is tightened on its next write.
    static func updateAttributes(value: String) -> [String: Any] {
        [kSecValueData as String: Data(value.utf8),
         kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
    }

    static func addAttributes(value: String, service: String, account: String, accessGroup: String?) -> [String: Any] {
        var attrs = baseQuery(service: service, account: account, accessGroup: accessGroup)
        attrs[kSecValueData as String] = Data(value.utf8)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return attrs
    }
}
