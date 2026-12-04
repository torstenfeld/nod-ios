import Foundation
import XCTest
@testable import NodKit

final class DecodingTests: XCTestCase {
    private func fixture(_ name: String, synthetic: Bool = false) throws -> Data {
        let dir = "Fixtures/nod-v0.10.3-2" + (synthetic ? "/synthetic" : "")
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: dir))
        return try Data(contentsOf: url)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }

    func testDecodesLiveState() throws {
        let state = try decode(AppState.self, fixture("state"))
        XCTAssertEqual(state.messages.count, 150)
        XCTAssertFalse(state.threadId.isEmpty)
        XCTAssertFalse(state.turns.isEmpty)
        XCTAssertFalse(state.tasks.isEmpty)
        _ = try decode([Schedule].self, fixture("schedules"))
        _ = try decode([NodTask].self, fixture("tasks"))
        _ = try decode(Preferences.self, fixture("preferences"))
        XCTAssertEqual(try decode(MessagePage.self, fixture("messages")).messages.count, 60)
    }

    func testEachSyntheticPresentationDecodes() throws {
        func presentation(_ type: String) throws -> Presentation {
            try decode(Presentation.self, fixture("presentation-\(type)", synthetic: true))
        }
        guard case .draft = try presentation("draft") else { return XCTFail("draft") }
        guard case .facts = try presentation("facts") else { return XCTFail("facts") }
        guard case .items = try presentation("items") else { return XCTFail("items") }
        guard case .schedule = try presentation("schedule") else { return XCTFail("schedule") }
        guard case .scheduleRun = try presentation("schedule-run") else { return XCTFail("schedule-run") }
        guard case .image = try presentation("image") else { return XCTFail("image") }
        for type in ["apps", "booking", "bug-report", "chart", "compare", "diagram", "flights", "map", "seats"] {
            guard case .unsupported(let t, let title) = try presentation(type) else {
                return XCTFail("\(type) should be unsupported")
            }
            XCTAssertEqual(t, type)
            XCTAssertEqual(title, "Synthetic \(type)")
        }
    }

    func testUnknownPresentationIsTolerated() throws {
        let message = try decode(Message.self, fixture("message-unknown-presentation", synthetic: true))
        XCTAssertEqual(message.presentation, .unknown(type: "hologram"))
        XCTAssertEqual(message.text, "Look at this")
    }

    func testPendingApprovalDecodes() throws {
        let message = try decode(Message.self, fixture("message-approval-pending", synthetic: true))
        XCTAssertEqual(message.approval?.state, .pending)
        XCTAssertEqual(message.approval?.fields, [Field(label: "To", value: "a@example.com")])
    }

    func testUnknownApprovalStateIsTolerated() throws {
        let json = #"{"id":"a","state":"zombie","title":"t","app":"x","slug":"x"}"#
        let approval = try decode(Approval.self, Data(json.utf8))
        XCTAssertEqual(approval.state, .unknown)
    }

    func testBrokenMessageIsSkippedNotFatal() throws {
        let good = #"{"id":"m1","role":"user","text":"hi","turnId":null,"createdAt":"2026-12-04T10:00:00.000Z","attachments":[]}"#
        let broken = #"{"id":42}"#
        let json = #"{"threadId":"t","messages":[\#(good),\#(broken),\#(good)],"turns":[]}"#
        let state = try decode(AppState.self, Data(json.utf8))
        XCTAssertEqual(state.messages.count, 2)
    }

    private func msg(_ extra: String) -> Data {
        Data(#"{"id":"m1","role":"assistant","text":"hi","createdAt":"2026-12-04T10:00:00.000Z",\#(extra)}"#.utf8)
    }

    func testMalformedApprovalKeepsMessage() throws {
        let m = try decode(Message.self, msg(#""approval":{"id":1}"#))
        XCTAssertEqual(m.text, "hi")
        XCTAssertNil(m.approval)
    }

    func testPresentationWithoutTypeKeepsMessage() throws {
        let m = try decode(Message.self, msg(#""presentation":{"title":"x"}"#))
        XCTAssertEqual(m.presentation, .unknown(type: ""))
        let m2 = try decode(Message.self, msg(#""presentation":"nope","interaction":5,"answerChoices":[],"replyTo":"x""#))
        XCTAssertEqual(m2.presentation, .unknown(type: ""))
        XCTAssertNil(m2.interaction); XCTAssertNil(m2.answerChoices); XCTAssertNil(m2.replyTo)
    }

    func testNonArrayMessagesKeyYieldsEmpty() throws {
        let state = try decode(AppState.self, Data(#"{"threadId":"t","messages":{},"turns":[]}"#.utf8))
        XCTAssertEqual(state.threadId, "t")
        XCTAssertTrue(state.messages.isEmpty)
    }

    func testAnswerChoicesPendingDecodes() throws {
        let json = #"{"id":"m","role":"assistant","text":"?","createdAt":"x","attachments":[],"answerChoicesPending":true}"#
        XCTAssertEqual(try decode(Message.self, Data(json.utf8)).answerChoicesPending, true)
    }

    func testCardCaptionAndSourcesDecode() throws {
        let json = #"{"type":"items","title":"T","caption":"C","sources":[{"label":"S","url":"https://x.example"},{"bad":1}],"items":[]}"#
        guard case .items(let items) = try decode(Presentation.self, Data(json.utf8)) else { return XCTFail() }
        XCTAssertEqual(items.caption, "C")
        XCTAssertEqual(items.sources.map(\.label), ["S"])
    }
}
