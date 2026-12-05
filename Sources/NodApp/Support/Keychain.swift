import Foundation
import NodKit
import Security

struct KeychainError: Error { let status: OSStatus }

/// Stores the whole `ServerConfig` (URL + token) as one generic-password item.
enum Keychain {
    enum LoadResult { case found(ServerConfig), notFound, locked }

    private static let service = "de.torstenfeld.nodios.server"
    private static let account = "config"

    static func load() -> LoadResult {
        var q = base()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess:
            guard let data = out as? Data, let config = try? JSONDecoder().decode(ServerConfig.self, from: data)
            else { return .notFound }
            return .found(config)
        case errSecInteractionNotAllowed:
            return .locked
        default:
            return .notFound
        }
    }

    static func save(_ config: ServerConfig) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(config),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(base() as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var q = base().merging(attributes) { $1 }
            if let group = AppGroup.id { q[kSecAttrAccessGroup as String] = group }
            status = SecItemAdd(q as CFDictionary, nil)
            if status != errSecSuccess, q[kSecAttrAccessGroup as String] != nil {
                // Usually -34018: the app-group entitlement did not survive signing; use the app's own keychain group.
                q.removeValue(forKey: kSecAttrAccessGroup as String)
                status = SecItemAdd(q as CFDictionary, nil)
            }
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func delete() {
        SecItemDelete(base() as CFDictionary)
    }

    private static func base() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

enum AppGroup {
    static let id = Bundle.main.object(forInfoDictionaryKey: "NodAppGroup") as? String

    /// The shared container if the group entitlement is present, else Application Support.
    static var directory: URL {
        if let id, let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
}
