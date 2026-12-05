import Foundation

public enum KeychainGroup {
    /// nil when the Info.plist value is missing, empty or still an unexpanded build variable.
    public static func resolve(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, !raw.contains("$(") else { return nil }
        return raw
    }
}

/// One credential item per keychain access group.
public protocol CredentialStore {
    /// The group shared by app and extensions; nil when unavailable (falls back to the own group).
    var sharedGroup: String? { get }
    /// `group: nil` means the target's own copies: every accessible group except `sharedGroup`.
    /// Throws only when the keychain is locked.
    func read(group: String?) throws -> Data?
    func write(_ data: Data, group: String?) throws
    func delete(group: String?)
}

extension CredentialStore {
    /// Moves the own (pre-shared) item into the shared group, unless one is there already.
    /// A failed shared write keeps the own item.
    public func migrate() {
        guard let sharedGroup else { return }
        do {
            guard try read(group: sharedGroup) == nil, let legacy = try read(group: nil) else { return }
            try write(legacy, group: sharedGroup)
            delete(group: nil)
        } catch {}
    }

    /// The shared item, else the own copy. Own copies are dropped once a shared item exists,
    /// so signing out in the app also ends an extension's old copy.
    public func load() throws -> Data? {
        if let sharedGroup, let data = try read(group: sharedGroup) {
            delete(group: nil)
            return data
        }
        return try read(group: nil)
    }

    /// Writes to the shared group, or to the own group if that fails (e.g. missing entitlement, -34018).
    public func save(_ data: Data) throws {
        if let sharedGroup, (try? write(data, group: sharedGroup)) != nil { return }
        try write(data, group: nil)
    }

    /// For an extension whose token was rejected: the shared item belongs to the app, which re-authenticates itself.
    public func deleteOwnCopy() {
        delete(group: nil)
    }

    public func deleteAll() {
        if let sharedGroup { delete(group: sharedGroup) }
        delete(group: nil)
    }
}
