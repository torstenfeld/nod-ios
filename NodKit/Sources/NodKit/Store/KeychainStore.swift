#if canImport(Security)
import Foundation
import Security

public struct KeychainError: Error { public let status: OSStatus }

/// The `ServerConfig` JSON as one generic password per access group, this device only, never synchronizable.
/// Service and account are the pre-shared ones, so the migration finds old items.
public struct KeychainStore: CredentialStore, Sendable {
    public let sharedGroup: String?

    public init(sharedGroup: String?) { self.sharedGroup = sharedGroup }

    private func query(_ group: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "de.torstenfeld.nodios.server",
                                kSecAttrAccount as String: "config"]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    /// A query without a group spans every accessible group, the shared one included; so own copies are
    /// addressed by the explicit groups they were found in.
    private func groups(_ group: String?) throws -> [String] {
        if let group { return [group] }
        var q = query(nil)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecInteractionNotAllowed { throw KeychainError(status: status) }
        return (out as? [[String: Any]] ?? []).compactMap { $0[kSecAttrAccessGroup as String] as? String }
            .filter { $0 != sharedGroup }
    }

    public func read(group: String?) throws -> Data? {
        for g in try groups(group) {
            var q = query(g)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            let status = SecItemCopyMatching(q as CFDictionary, &out)
            if status == errSecInteractionNotAllowed { throw KeychainError(status: status) }
            if status == errSecSuccess, let data = out as? Data { return data }
        }
        return nil
    }

    public func write(_ data: Data, group: String?) throws {
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = errSecItemNotFound
        for g in try groups(group) {
            status = SecItemUpdate(query(g) as CFDictionary, attributes as CFDictionary)
        }
        if status == errSecItemNotFound {
            // Without a group the item lands in the default group, the first of keychain-access-groups.
            status = SecItemAdd(query(group).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func delete(group: String?) {
        for g in (try? groups(group)) ?? [] { SecItemDelete(query(g) as CFDictionary) }
    }
}
#endif
