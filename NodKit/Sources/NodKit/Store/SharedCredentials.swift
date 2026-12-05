import Foundation

public enum KeychainGroup {
    /// nil when the Info.plist value is missing, empty or still an unexpanded build variable.
    public static func resolve(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, !raw.contains("$(") else { return nil }
        return raw
    }

    /// The target's private group: the shared group's team prefix ("TEAMID.") plus the bundle ID.
    public static func own(shared: String, bundleID: String?) -> String? {
        guard let bundleID, let dot = shared.firstIndex(of: ".") else { return nil }
        return shared[...dot] + bundleID
    }
}

/// One credential item per keychain access group.
public protocol CredentialStore {
    /// The group shared by app and extensions; nil when unusable (xtool dev builds).
    var sharedGroup: String? { get }
    /// `group: nil` means the target's own private group (unscoped only when `sharedGroup` is nil).
    /// Throws only when the keychain is locked.
    func read(group: String?) throws -> Data?
    /// Insert or update.
    func write(_ data: Data, group: String?) throws
    /// Insert only; false when the item exists already.
    func insert(_ data: Data, group: String) throws -> Bool
    /// 0 on success or when there was nothing to delete, else the OSStatus.
    @discardableResult func delete(group: String?) -> Int32
}

extension CredentialStore {
    /// App start: copies the own pre-shared item into the shared group. A shared item written meanwhile
    /// (e.g. by the extension) wins; the own copy goes only once a shared item exists.
    public func migrate() {
        guard let sharedGroup else { return }
        do {
            if try read(group: sharedGroup) == nil, let legacy = try read(group: nil) {
                _ = try insert(legacy, group: sharedGroup)
            }
            if try read(group: sharedGroup) != nil { delete(group: nil) }
        } catch {}
    }

    /// App: the shared item, else the own copy (no shared group, or the migration failed).
    public func load() throws -> Data? {
        migrate()
        if let sharedGroup, let data = try read(group: sharedGroup) { return data }
        return try read(group: nil)
    }

    /// Extension: only the shared item, so signing out in the app also signs the extension out;
    /// its own pre-shared copy is dropped. Without a shared group its own copy, nothing deleted.
    public func loadForExtension() throws -> Data? {
        guard let sharedGroup else { return try read(group: nil) }
        delete(group: nil)
        return try read(group: sharedGroup)
    }

    /// Writes to the shared group, or to the own group if that fails (e.g. missing entitlement, -34018).
    public func save(_ data: Data) throws {
        if let sharedGroup, (try? write(data, group: sharedGroup)) != nil { return }
        try write(data, group: nil)
    }

    /// Sign-out, best effort: 0, or the first failing OSStatus.
    @discardableResult public func deleteAll() -> Int32 {
        let shared = sharedGroup.map { delete(group: $0) } ?? 0
        let own = delete(group: nil)
        return shared != 0 ? shared : own
    }
}
