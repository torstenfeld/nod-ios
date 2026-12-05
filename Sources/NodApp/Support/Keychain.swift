import Foundation
import NodKit
import os

/// Stores the whole `ServerConfig` (URL + token) in the keychain group shared with the extensions.
enum Keychain {
    enum LoadResult { case found(ServerConfig), notFound, locked }

    private static let store = KeychainStore(
        sharedGroup: KeychainGroup.resolve(Bundle.main.object(forInfoDictionaryKey: "NodKeychainGroup") as? String),
        bundleID: Bundle.main.bundleIdentifier)
    private static let log = Logger(subsystem: "de.torstenfeld.nodios", category: "keychain")

    static func load() -> LoadResult {
        do {
            guard let data = try store.load(), let config = try? JSONDecoder().decode(ServerConfig.self, from: data)
            else { return .notFound }
            return .found(config)
        } catch {
            return .locked
        }
    }

    static func save(_ config: ServerConfig) throws {
        try store.save(JSONEncoder().encode(config))
    }

    static func delete() {
        let status = store.deleteAll()
        if status != 0 { log.error("sign-out: keychain delete failed, OSStatus \(status, privacy: .public)") }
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
