import Foundation
import XCTest
@testable import NodKit

final class ApprovalSenderTests: XCTestCase {
    func message(state: String = "pending") throws -> Message {
        let json = #"{"id":"m1","role":"assistant","text":"ok?","createdAt":"2026-01-01T00:00:00Z","attachments":[],"approval":{"id":"ap1","state":"\#(state)","title":"t","app":"a","slug":"s","fields":[]}}"#
        return try JSONDecoder().decode(Message.self, from: Data(json.utf8))
    }
    func sender(_ t: ScriptedTransport) -> ApprovalSender {
        ApprovalSender(client: NodClient(
            config: ServerConfig(baseURL: URL(string: "https://nod.example")!, token: "tok"), transport: t))
    }

    func testApprovalNeverTouchesOutbox() async throws {
        let t = ScriptedTransport(); t.replies = [.ok(okSubmit)]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let r = await sender(t).answer(message: try message(), approved: true, threadId: "th")
        XCTAssertEqual(r, .sent)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(t.requests.count, 1)
    }

    func testApproval409IsAlreadyHandled() async throws {
        let t = ScriptedTransport(); t.replies = [.status(409, #"{"error":"This approval is no longer waiting for an answer."}"#)]
        let r = await sender(t).answer(message: try message(), approved: true, threadId: "th")
        XCTAssertEqual(r, .alreadyHandled)
    }

    func testNonPendingSkipsRequest() async throws {
        let t = ScriptedTransport()
        let r = await sender(t).answer(message: try message(state: "done"), approved: true, threadId: "th")
        XCTAssertEqual(r, .alreadyHandled)
        XCTAssertTrue(t.requests.isEmpty)
    }

    func testUnreachableIsGermanFailure() async throws {
        let t = ScriptedTransport(); t.replies = [.fail]
        let r = await sender(t).answer(message: try message(), approved: false, threadId: "th")
        XCTAssertEqual(r, .failed("Server nicht erreichbar"))
    }

    func testDoubleApproveSendsSameId() async throws {
        let t = ScriptedTransport(); t.replies = [.ok(okSubmit), .ok(okSubmit)]
        let s = sender(t); let m = try message()
        _ = await s.answer(message: m, approved: true, threadId: "th")
        _ = await s.answer(message: m, approved: true, threadId: "th")
        let ids = t.bodies().map { $0["clientMessageId"] as? String }
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(ids[0], ids[1])
    }
}
