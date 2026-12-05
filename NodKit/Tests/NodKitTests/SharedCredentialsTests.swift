import Foundation
import XCTest
@testable import NodKit

/// Items keyed by access group; "own" stands for the target's default group, i.e. what `group: nil` reaches.
final class MemoryStore: CredentialStore, @unchecked Sendable {
    let sharedGroup: String?
    var items: [String: Data] = [:]
    var locked = false
    var sharedEntitled = true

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

    func delete(group: String?) { items[key(group)] = nil }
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

    func testMigrationMovesLegacyItem() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        store.migrate()
        XCTAssertEqual(store.items, [shared: old])
    }

    func testMigrationLeavesExistingSharedItem() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        store.migrate()
        XCTAssertEqual(store.items, ["own": old, shared: new])
    }

    func testMigrationWithoutSharedGroupDoesNothing() {
        let store = MemoryStore(sharedGroup: nil, items: ["own": old])
        store.migrate()
        XCTAssertEqual(store.items, ["own": old])
    }

    func testMigrationKeepsLegacyWhenSharedWriteFails() {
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

    func testDeleteAllRemovesSharedAndLegacy() {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        store.deleteAll()
        XCTAssertEqual(store.items, [:])
    }

    func testDeleteOwnCopyKeepsSharedItem() throws {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        store.deleteOwnCopy()
        XCTAssertEqual(store.items, [shared: new])
        XCTAssertEqual(try store.load(), new)
    }

    func testLoadPrefersSharedAndDropsLegacyCopy() throws {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old, shared: new])
        XCTAssertEqual(try store.load(), new)
        XCTAssertEqual(store.items, [shared: new])
    }

    func testLoadFallsBackToOwnCopy() throws {
        let store = MemoryStore(sharedGroup: shared, items: ["own": old])
        XCTAssertEqual(try store.load(), old)
        store.sharedEntitled = false
        XCTAssertEqual(try store.load(), old)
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
}
