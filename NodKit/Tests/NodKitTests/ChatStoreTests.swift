import Foundation
import XCTest
@testable import NodKit

final class ChatStoreTests: XCTestCase {
    private func msg(_ id: String, role: String = "assistant", turn: String? = nil, stream: String? = nil, approval: String? = nil,
                     at createdAt: String = "2026-01-01T00:00:00Z") throws -> Message {
        var o: [String: Any] = ["id": id, "role": role, "text": "t-\(id)", "createdAt": createdAt, "attachments": []]
        if let turn { o["turnId"] = turn }
        if let stream { o["streamId"] = stream }
        if let approval {
            o["approval"] = ["id": "a\(id)", "state": approval, "title": "T", "app": "A", "slug": "s", "fields": []]
        }
        return try JSONDecoder().decode(Message.self, from: JSONSerialization.data(withJSONObject: o))
    }

    private func state(_ messages: [Message], activity: [[String: Any]] = []) throws -> AppState {
        let enc = try messages.map { m -> [String: Any] in
            var o: [String: Any] = ["id": m.id, "role": m.role.rawValue, "text": m.text, "createdAt": m.createdAt, "attachments": []]
            if let t = m.turnId { o["turnId"] = t }
            if let a = m.approval { o["approval"] = ["id": a.id, "state": "\(a.state)", "title": "T", "app": "A", "slug": "s", "fields": []] }
            return o
        }
        let json: [String: Any] = ["threadId": "th", "messages": enc, "turns": [], "tasks": [], "activity": activity, "hasEarlierMessages": false]
        return try JSONDecoder().decode(AppState.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func delta(_ text: String, turn: String = "t1", stream: String? = nil, done: Bool = false, thread: String = "th") -> NodEvent {
        .delta(Delta(threadId: thread, turnId: turn, text: text, streamId: stream, done: done))
    }

    func testRefreshRequestsState() {
        let snap = ChatSnapshot.empty(threadId: "th")
        let (out, refresh) = ChatReducer.apply(event: .refresh, to: snap)
        XCTAssertTrue(refresh)
        XCTAssertEqual(out, snap)
    }

    func testDeltasAccumulatePerTurn() {
        var s = ChatSnapshot.empty()
        for e in [delta("Hel"), delta("lo"), delta("X", turn: "t2")] { s = ChatReducer.apply(event: e, to: s).0 }
        XCTAssertEqual(s.streaming["t1"]?.text, "Hello")
        XCTAssertEqual(s.streaming["t2"]?.text, "X")
        XCTAssertEqual(s.streaming["t1"]?.turnId, "t1")
    }

    func testDeltaChunksAppendPerStream() {
        var s = ChatSnapshot.empty()
        for e in [delta("a", stream: "s1"), delta("b", stream: "s2"), delta("c", stream: "s1")] { s = ChatReducer.apply(event: e, to: s).0 }
        XCTAssertEqual(s.streaming["s1"]?.text, "ac")
        XCTAssertEqual(s.streaming["s2"]?.text, "b")
        XCTAssertNil(s.streaming["t1"])
    }

    func testDoneDeltaRequestsRefresh() {
        var s = ChatReducer.apply(event: delta("hi"), to: .empty()).0
        let (out, refresh) = ChatReducer.apply(event: delta("", done: true), to: s)
        s = out
        XCTAssertTrue(refresh)
        XCTAssertEqual(s.streaming["t1"]?.done, true)
        XCTAssertEqual(s.streaming["t1"]?.text, "hi")
        XCTAssertFalse(ChatReducer.apply(event: delta("x"), to: .empty()).needsRefresh)
    }

    func testFinalMessageWinsOverStaleDelta() throws {
        var s = ChatReducer.apply(event: delta("partial"), to: .empty(threadId: "th")).0
        s = ChatReducer.apply(state: try state([try msg("m1", turn: "t1")]), to: s)
        XCTAssertTrue(s.streaming.isEmpty)
        XCTAssertEqual(s.messages.map(\.id), ["m1"])
        let other = ChatReducer.apply(event: delta("p", turn: "t9"), to: s).0
        s = ChatReducer.apply(state: try state([try msg("m1", turn: "t1")]), to: other)
        XCTAssertEqual(s.streaming["t9"]?.text, "p")
    }

    func testPendingRemovedWhenServerHasMessage() throws {
        let id = UUID()
        var s = ChatSnapshot.empty()
        s.pending = [PendingSend(clientMessageId: id, text: "yo", status: .sending),
                     PendingSend(clientMessageId: UUID(), text: "other", status: .waiting)]
        s = ChatReducer.apply(state: try state([try msg(id.uuidString.lowercased(), role: "user")]), to: s)
        XCTAssertEqual(s.pending.map(\.text), ["other"])
    }

    func testPendingApprovalsDerived() throws {
        let s = ChatReducer.apply(state: try state([try msg("a", approval: "pending"), try msg("b", approval: "done"), try msg("c")]), to: .empty())
        XCTAssertEqual(s.pendingApprovals.map(\.id), ["a"])
    }

    func testActivityDrivesWorking() throws {
        let act = try JSONDecoder().decode([Activity].self, from: JSONSerialization.data(withJSONObject:
            [["turnId": "t1", "since": "x", "doing": "d"]]))
        var s = ChatReducer.apply(event: .activity(act), to: .empty()).0
        XCTAssertTrue(s.working)
        s = ChatReducer.apply(event: .activity([]), to: s).0
        XCTAssertFalse(s.working)
        XCTAssertEqual(ChatReducer.apply(event: .working, to: s).0, s)
    }

    func testAppendEarlierDedupes() throws {
        var s = ChatSnapshot.empty()
        s.messages = [try msg("3"), try msg("4")]
        let out = ChatReducer.appendEarlier([try msg("1"), try msg("2"), try msg("3")], to: s)
        XCTAssertEqual(out.messages.map(\.id), ["1", "2", "3", "4"])
    }

    func testLateDeltaAfterFinalMessageIgnored() throws {
        var s = ChatReducer.apply(state: try state([try msg("m1", turn: "t1")]), to: .empty(threadId: "th"))
        s = ChatReducer.apply(event: delta("late"), to: s).0
        XCTAssertTrue(s.streaming.isEmpty)
    }

    func testThreadSwitchClearsStreams() throws {
        var s = ChatReducer.apply(event: delta("x", turn: "t9", thread: "old"), to: .empty(threadId: "old")).0
        XCTAssertEqual(s.streaming.count, 1)
        s.pending = [PendingSend(clientMessageId: UUID(), text: "keep", status: .waiting)]
        s = ChatReducer.apply(state: try state([]), to: s)
        XCTAssertTrue(s.streaming.isEmpty)
        XCTAssertEqual(s.pending.count, 1)
    }

    func testDeltaForOtherThreadIgnored() {
        let foreign = NodEvent.delta(Delta(threadId: "other", turnId: "t1", text: "x", streamId: nil, done: false))
        XCTAssertTrue(ChatReducer.apply(event: foreign, to: .empty(threadId: "th")).0.streaming.isEmpty)
    }

    func testDoneStreamDroppedOnState() throws {
        var s = ChatReducer.apply(event: delta("hi"), to: .empty(threadId: "th")).0
        s = ChatReducer.apply(event: delta("", done: true), to: s).0
        s = ChatReducer.apply(state: try state([]), to: s)
        XCTAssertTrue(s.streaming.isEmpty)
    }

    func testEarlierPagesSurviveRefresh() throws {
        func at(_ n: Int) -> String { "2026-12-04T10:0\(n):00.000Z" }
        var s = ChatReducer.apply(state: try state([try msg("3", at: at(3)), try msg("4", at: at(4))]), to: .empty(threadId: "th"))
        s = ChatReducer.appendEarlier([try msg("1", approval: "pending", at: at(1)), try msg("2", at: at(2))], to: s)
        s = ChatReducer.apply(state: try state([try msg("4", at: at(4)), try msg("5", at: at(5))]), to: s)
        XCTAssertEqual(s.messages.map(\.id), ["1", "2", "3", "4", "5"])
        XCTAssertEqual(s.pendingApprovals.map(\.id), ["1"])
        // A window that no longer overlaps (many new messages while suspended) must not leave a silent hole.
        s = ChatReducer.apply(state: try state([try msg("8", at: at(8)), try msg("9", at: at(9))]), to: s)
        XCTAssertEqual(s.messages.map(\.id), ["8", "9"])
        s = ChatReducer.apply(state: try state([]), to: s)
        XCTAssertTrue(s.messages.isEmpty)
    }
}
