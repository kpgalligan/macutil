import Foundation
import Security

/// Holds the Anthropic API key.
@MainActor
public protocol APIKeyStoring: AnyObject {
    func load() -> String?
    func save(_ key: String) throws
    func delete() throws
}

public struct KeychainError: Error, Equatable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }
}

/// A generic password in the login keychain. Read once per process, then cached.
@MainActor
public final class KeychainAPIKeyStore: APIKeyStoring {
    private let service: String
    private let account: String
    private var loaded = false
    private var cached: String?

    public init(service: String = "dev.macey.Macey", account: String = "anthropic-api-key") {
        self.service = service
        self.account = account
    }

    public func load() -> String? {
        if loaded { return cached }
        loaded = true
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty {
            cached = key
        } else {
            cached = nil
        }
        return cached
    }

    public func save(_ key: String) throws {
        let data = Data(key.utf8)
        let update = [kSecValueData as String: data] as CFDictionary
        var status = SecItemUpdate(baseQuery() as CFDictionary, update)
        if status == errSecItemNotFound {
            var add = baseQuery()
            add[kSecValueData as String] = data
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        loaded = true
        cached = key
    }

    public func delete() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
        loaded = true
        cached = nil
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
