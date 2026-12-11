import Foundation
import Security

/// Holds the user's AI provider key. Never logged or persisted elsewhere.
public protocol KeyStore: Sendable {
    func save(_ key: String) throws
    func load() throws -> String?
    func delete() throws
}

public struct KeychainError: Error, Equatable {
    public let status: OSStatus
}

/// Keychain item `WhenUnlockedThisDeviceOnly` (not synced, not in backups).
public struct KeychainKeyStore: KeyStore {
    /// SecItem functions, injectable so tests never touch the real Keychain.
    struct Calls: Sendable {
        let add: @Sendable ([String: Any]) -> OSStatus
        let copy: @Sendable ([String: Any]) -> (OSStatus, Data?)
        let delete: @Sendable ([String: Any]) -> OSStatus
    }

    let account: String
    let calls: Calls

    public init(account: String) {
        self.init(account: account, calls: .system)
    }

    init(account: String, calls: Calls) {
        self.account = account
        self.calls = calls
    }

    var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "crux.ai-key",
            kSecAttrAccount as String: account,
        ]
    }

    public func save(_ key: String) throws {
        try delete()
        var item = query
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = Data(key.utf8)
        let status = calls.add(item)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func load() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, data) = calls.copy(q)
        switch status {
        case errSecSuccess: return data.map { String(decoding: $0, as: UTF8.self) }
        case errSecItemNotFound: return nil
        default: throw KeychainError(status: status)
        }
    }

    public func delete() throws {
        let status = calls.delete(query)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
