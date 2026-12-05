import Foundation
import XCTest
@testable import NodKit

/// Items keyed by access group; "own" stands for the target's private group, i.e. what `group: nil` reaches.
final class MemoryStore: CredentialStore, @unchecked Sendable {
    let sharedGroup: String?
    var items: [String: Data] = [:]
    var locked = false
    var sharedEntitled = true
    var deleteStatus: Int32 = 0
    var beforeInsert: (() -> Void)?

    init(sharedGroup: String?, items: [String: Data] = [:]) {
        self.sharedGroup = sharedGroup
        self.items = items
    }

    struct Failure: Error {}
    private func key(_ group: String?) -> String { group ?? "own" }

    func read(group: String?) throws -> Data? {
        if locked { throw Failure() }
        if group != nil, !sharedEntitled { return nil }
        return items[key(group)]
    }

    func write(_ data: Data, group: String?) throws {
        if locked || (group != nil && !sharedEntitled) { throw Failure() }
        items[key(group)] = data
    }

    func insert(_ data: Data, group: String) throws -> Bool {
        beforeInsert?()
        if locked || !sharedEntitled { throw Failure() }
        if items[group] != nil { return false }
        items[group] = data
        return true
    }

    func delete(group: String?) -> Int32 {
        items[key(group)] = nil
        return deleteStatus
    }
}

final class SharedCredentialsTests: XCTestCase {
    let shared = "TEAM.de.torstenfeld.nod.shared"
    let old = Data("old".utf8)
    let new = Data("new".utf8)

    func testResolveRejectsMissingEmptyAndUnexpanded() {
        XCTAssertNil(KeychainGroup.resolve(nil))
        XCTAssertNil(KeychainGroup.resolve(""))
        XCTAssertNil(KeychainGroup.resolve("$(AppIdentifierPrefix)de.torstenfeld.nod.shared"))
        XCTAssertEqual(KeychainGroup.resolve(shared), shared)
    }

    func testOwnGroupIsTeamPrefixPlusBundleID() {
        XCTAssertEqual(KeychainGroup.own(shared: shared, bundleID: "de.torstenfeld.nod.share"), "TEAM.de.torstenfeld.nod.share")
        XCTAssertNil(KeychainGroup.own(shared: shared, bundleID: nil))
        XCTAssertNil(KeychainGroup.own(shared: "noprefix", bundleID: "de.torstenfeld.nod"))
    }

    // MARK: App

    func testMigrationMovesLegacyItem() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        store.migrate()
        XCTAssertEqual(store.items, [shared: old])
    }

    func testMigrationKeepsExistingSharedItemAndDropsLegacy() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        store.migrate()
        XCTAssertEqual(store.items, [shared: new])
    }

    func testMigrationKeepsSharedItemInsertedMeanwhile() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        store.beforeInsert = { store.items[self.shared] = self.new }
        store.migrate()
        XCTAssertEqual(store.items, [shared: new])
    }

    func testMigrationWithoutSharedGroupDoesNothing() {
        let store = MemoryStore(sharedGroup: nil, items: ["own": old])
        store.migrate()
        XCTAssertEqual(store.items, ["own": old])
    }

    func testMigrationKeepsLegacyWhenSharedInsertFails() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        store.sharedEntitled = false
        store.migrate()
        XCTAssertEqual(store.items, ["own": old])
    }

    func testMigrationSkipsLockedKeychain() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        store.locked = true
        store.migrate()
        XCTAssertEqual(store.items, ["own": old])
    }

    func testLoadMigratesAndPrefersShared() throws {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        XCTAssertEqual(try store.load(), new)
        XCTAssertEqual(store.items, [shared: new])

        let legacyOnly = MemoryStore(sharedGroup: shared, items: ["own": old])
        XCTAssertEqual(try legacyOnly.load(), old)
        XCTAssertEqual(legacyOnly.items, [shared: old])
    }

    func testLoadFallsBackToOwnCopy() throws {
        let unentitled = MemoryStore(sharedGroup: shared, items: ["own": old])
        unentitled.sharedEntitled = false
        XCTAssertEqual(try unentitled.load(), old)
        XCTAssertEqual(try MemoryStore(sharedGroup: nil, items: ["own": old]).load(), old)
    }

    func testLoadThrowsWhenLocked() {
        let store = MemoryStore(sharedGroup: shared, items: [shared: new])
        store.locked = true
        XCTAssertThrowsError(try store.load())
    }

    func testSaveWritesSharedElseOwnGroup() throws {
        let store = MemoryStore(sharedGroup: shared)
        try store.save(new)
        XCTAssertEqual(store.items, [shared: new])

        let fallback = MemoryStore(sharedGroup: shared)
        fallback.sharedEntitled = false
        try fallback.save(new)
        XCTAssertEqual(fallback.items, ["own": new])
    }

    func testDeleteAllRemovesSharedAndLegacy() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        XCTAssertEqual(store.deleteAll(), 0)
        XCTAssertEqual(store.items, [:])
    }

    func testDeleteAllReportsFailure() {
        let store = MemoryStore(sharedGroup: shared, items: [shared: new])
        store.deleteStatus = -25308
        XCTAssertEqual(store.deleteAll(), -25308)
    }

    // MARK: Extension

    func testExtensionUsesOnlySharedAndDropsOwnCopy() throws {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        XCTAssertEqual(try store.loadForExtension(), new)
        XCTAssertEqual(store.items, [shared: new])
    }

    func testExtensionIgnoresOwnCopyAfterAppSignOut() throws {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        XCTAssertNil(try store.loadForExtension())
        XCTAssertEqual(store.items, [:])
    }

    func testExtensionWithoutSharedGroupUsesOwnCopyAndDeletesNothing() throws {
        let store = MemoryStore(sharedGroup: nil, items: ["own": old])
        XCTAssertEqual(try store.loadForExtension(), old)
        XCTAssertEqual(store.items, ["own": old])
    }
}
