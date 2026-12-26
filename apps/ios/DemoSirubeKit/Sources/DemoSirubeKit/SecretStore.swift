import Foundation
import Security

public protocol SecretStore: Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

/// synchronizable でなければ、この端末だけに保存し、バックアップや別の端末には移さない
public struct KeychainStore: SecretStore {
    private let service: String

    private let synchronizable: Bool

    public init(service: String, synchronizable: Bool = false) {
        self.service = service
        self.synchronizable = synchronizable
    }

    private func query(_ key: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
        ]
        if synchronizable { query[kSecAttrSynchronizable as String] = true }
        return query
    }

    public func data(for key: String) -> Data? {
        var request = query(key)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        return SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
    }

    public func set(_ data: Data?, for key: String) {
        SecItemDelete(query(key) as CFDictionary)
        guard let data else { return }
        var item = query(key)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = synchronizable
            ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

public final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    public init() {}
    public func data(for key: String) -> Data? { lock.withLock { values[key] } }
    public func set(_ data: Data?, for key: String) { lock.withLock { values[key] = data } }
}
