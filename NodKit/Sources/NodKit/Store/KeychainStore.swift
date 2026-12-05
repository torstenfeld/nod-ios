#if canImport(Security)
import Foundation
import Security

public struct KeychainError: Error { public let status: OSStatus }

/// The `ServerConfig` JSON as one generic password per access group, this device only, never synchronizable.
/// Service and account are the pre-shared ones, so the migration finds old items.
public struct KeychainStore: CredentialStore, Sendable {
    public let sharedGroup: String?
    /// Team prefix + bundle ID. nil (unscoped queries, as before the shared group) only without a shared group.
    private let ownGroup: String?

    /// The shared group counts only if the own group can be derived and the entitlement is present.
    public init(sharedGroup: String?, bundleID: String?) {
        if let sharedGroup, let own = KeychainGroup.own(shared: sharedGroup, bundleID: bundleID),
           SecItemCopyMatching(Self.query(sharedGroup) as CFDictionary, nil) != errSecMissingEntitlement {
            (self.sharedGroup, ownGroup) = (sharedGroup, own)
        } else {
            (self.sharedGroup, ownGroup) = (nil, nil)
        }
    }

    private static func query(_ group: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "de.torstenfeld.nodios.server",
                                kSecAttrAccount as String: "config"]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    private static func attributes(_ data: Data) -> [String: Any] {
        [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
    }

    public func read(group: String?) throws -> Data? {
        var q = Self.query(group ?? ownGroup)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecInteractionNotAllowed { throw KeychainError(status: status) }
        return status == errSecSuccess ? out as? Data : nil
    }

    public func write(_ data: Data, group: String?) throws {
        let q = Self.query(group ?? ownGroup)
        var status = SecItemUpdate(q as CFDictionary, Self.attributes(data) as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(Self.attributes(data)) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func insert(_ data: Data, group: String) throws -> Bool {
        let status = SecItemAdd(Self.query(group).merging(Self.attributes(data)) { $1 } as CFDictionary, nil)
        if status == errSecDuplicateItem { return false }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return true
    }

    @discardableResult public func delete(group: String?) -> Int32 {
        let status = SecItemDelete(Self.query(group ?? ownGroup) as CFDictionary)
        return status == errSecItemNotFound ? errSecSuccess : status
    }
}
#endif
