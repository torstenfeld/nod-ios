import Foundation
import XCTest
@testable import NodKit

final class ReplyWatchTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func msg(_ id: String, role: String = "assistant", text: String) throws -> Message {
        let o: [String: Any] = ["id": id, "role": role, "text": text, "turnId": "t1",
                                "createdAt": "2026-01-01T00:00:00Z", "attachments": []]
        return try JSONDecoder().decode(Message.self, from: JSONSerialization.data(withJSONObject: o))
    }

    private func busy() throws -> Activity {
        let o: [String: Any] = ["turnId": "t1", "since": "2026-01-01T00:00:00Z", "doing": "tool"]
        return try JSONDecoder().decode(Activity.self, from: JSONSerialization.data(withJSONObject: o))
    }

    func testReplyIsReadOnlyAfterTheTurnSettled() throws {
        var w = ReplyWatch(turnId: "t1", snapshot: .empty(threadId: "th"), now: t0)
        var s = ChatSnapshot.empty(threadId: "th")
        XCTAssertEqual(w.update(s, now: t0), .wait)
        s.messages = [try msg("a1", text: "Moin")]
        XCTAssertEqual(w.update(s, now: t0 + 1), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 2.7), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 2.85), .deliver(.replyArrived(messageId: "a1", text: "Moin")))
    }

    func testActivityGapDoesNotCutTheReply() throws {
        var w = ReplyWatch(turnId: "t1", snapshot: .empty(threadId: "th"), now: t0)
        var s = ChatSnapshot.empty(threadId: "th")
        s.messages = [try msg("a1", text: "Moment")]
        XCTAssertEqual(w.update(s, now: t0), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 1), .wait)
        s.activity = [try busy()]
        XCTAssertEqual(w.update(s, now: t0 + 2), .wait)
        s.activity = []
        s.messages.append(try msg("a2", text: "Fertig"))
        XCTAssertEqual(w.update(s, now: t0 + 3), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 4.85), .deliver(.replyArrived(messageId: "a2", text: "Moment\nFertig")))
    }

    func testTimeoutWithoutProgress() throws {
        var w = ReplyWatch(turnId: "t1", snapshot: .empty(threadId: "th"), now: t0)
        var s = ChatSnapshot.empty(threadId: "th")
        XCTAssertEqual(w.update(s, now: t0 + 89), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 91), .timedOut)
        var w2 = ReplyWatch(turnId: "t1", snapshot: .empty(threadId: "th"), now: t0)
        s.activity = [try busy()]
        s.messages = [try msg("a1", text: "Teil")]
        XCTAssertEqual(w2.update(s, now: t0 + 1), .wait)
        XCTAssertEqual(w2.update(s, now: t0 + 92), .deliver(.replyArrived(messageId: "a1", text: "Teil")))
    }

    func testProgressExtendsTheTimeout() throws {
        var w = ReplyWatch(turnId: "t1", snapshot: .empty(threadId: "th"), now: t0)
        var s = ChatSnapshot.empty(threadId: "th")
        s.activity = [try busy()]
        XCTAssertEqual(w.update(s, now: t0 + 80), .wait)
        s.streaming = ["s": StreamingText(turnId: "t1", text: "Hal")]
        XCTAssertEqual(w.update(s, now: t0 + 85), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 170), .wait)
        XCTAssertEqual(w.update(s, now: t0 + 176), .timedOut)
    }
}
