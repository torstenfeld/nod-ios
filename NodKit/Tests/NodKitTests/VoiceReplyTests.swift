import Foundation
import XCTest
@testable import NodKit

final class VoiceReplyTests: XCTestCase {
    private func msg(_ id: String, role: String = "assistant", turn: String? = "t1", text: String = "",
                     extra: [String: Any] = [:]) throws -> Message {
        var o: [String: Any] = ["id": id, "role": role, "text": text, "createdAt": "2026-01-01T00:00:00Z", "attachments": []]
        if let turn { o["turnId"] = turn }
        o.merge(extra) { $1 }
        return try JSONDecoder().decode(Message.self, from: JSONSerialization.data(withJSONObject: o))
    }

    private func activity(_ turn: String, step: String = "x") throws -> Activity {
        let o: [String: Any] = ["turnId": turn, "since": "2026-01-01T00:00:00Z", "doing": "tool", "step": step]
        return try JSONDecoder().decode(Activity.self, from: JSONSerialization.data(withJSONObject: o))
    }

    func testTurnIdOfDeliveredUserMessage() throws {
        let id = UUID()
        var s = ChatSnapshot.empty(threadId: "th")
        XCTAssertNil(VoiceReply.turnId(clientMessageId: id, in: s))
        s.messages = [try msg(id.uuidString.lowercased(), role: "user", turn: "t9", text: "hallo")]
        XCTAssertEqual(VoiceReply.turnId(clientMessageId: id, in: s), "t9")
    }

    func testFailureOfPendingSend() {
        let id = UUID()
        var s = ChatSnapshot.empty(threadId: "th")
        s.pending = [PendingSend(clientMessageId: id, text: "a", status: .waiting)]
        XCTAssertNil(VoiceReply.failure(clientMessageId: id, in: s))
        s.pending = [PendingSend(clientMessageId: id, text: "a", status: .failed("Fehler 400: kaputt"))]
        XCTAssertEqual(VoiceReply.failure(clientMessageId: id, in: s), "Fehler 400: kaputt")
    }

    func testReplyJoinsAssistantMessagesOfTheTurn() throws {
        var s = ChatSnapshot.empty(threadId: "th")
        XCTAssertNil(VoiceReply.input(turnId: "t1", in: s))
        s.messages = [try msg("u", role: "user", text: "frage"), try msg("a1", text: "**Moin**"),
                      try msg("x", turn: "t0", text: "alt"), try msg("a2", text: "Zweitens")]
        XCTAssertEqual(VoiceReply.input(turnId: "t1", in: s), .replyArrived(messageId: "a2", text: "Moin\nZweitens"))
    }

    func testBusyWhileActivityOrStreamForTurn() throws {
        var s = ChatSnapshot.empty(threadId: "th")
        XCTAssertFalse(VoiceReply.isBusy(turnId: "t1", in: s))
        s.activity = [try activity("t1")]
        XCTAssertTrue(VoiceReply.isBusy(turnId: "t1", in: s))
        s.activity = [try activity("t2")]
        XCTAssertFalse(VoiceReply.isBusy(turnId: "t1", in: s))
        s.streaming = ["s1": StreamingText(turnId: "t1", text: "Hal")]
        XCTAssertTrue(VoiceReply.isBusy(turnId: "t1", in: s))
        s.streaming = ["s1": StreamingText(turnId: "t1", text: "Hallo", done: true)]
        XCTAssertFalse(VoiceReply.isBusy(turnId: "t1", in: s))
    }

    func testProgressChangesWithActivityAndStream() throws {
        var s = ChatSnapshot.empty(threadId: "th")
        let before = VoiceReply.progress(turnId: "t1", in: s)
        s.activity = [try activity("t1", step: "Suche")]
        let searching = VoiceReply.progress(turnId: "t1", in: s)
        XCTAssertNotEqual(before, searching)
        s.activity = [try activity("t1", step: "Lese")]
        XCTAssertNotEqual(searching, VoiceReply.progress(turnId: "t1", in: s))
        let other = VoiceReply.progress(turnId: "t1", in: s)
        s.activity.append(try activity("t2"))
        XCTAssertEqual(other, VoiceReply.progress(turnId: "t1", in: s))
    }

    func testAudioOnlyReplyPlaysArtifact() throws {
        var s = ChatSnapshot.empty(threadId: "th")
        let audio: [String: Any] = ["id": "art1", "name": "a.m4a", "mimeType": "audio/mp4", "url": "/api/artifacts/art1"]
        s.messages = [try msg("a1", extra: ["attachments": [audio]])]
        XCTAssertEqual(VoiceReply.input(turnId: "t1", in: s), .audioReplyArrived(messageId: "a1", artifactId: "art1"))
        s.messages = [try msg("a1", text: "Hier", extra: ["attachments": [audio]])]
        XCTAssertEqual(VoiceReply.input(turnId: "t1", in: s), .replyArrived(messageId: "a1", text: "Hier"))
    }

    func testChoicesAndCardsAreSpoken() throws {
        let choices: [String: Any] = ["multiple": false, "options": [["id": "1", "label": "Ja"], ["id": "2", "label": "Nein"]]]
        let m = try msg("a1", text: "Soll ich?", extra: ["answerChoices": choices])
        XCTAssertEqual(VoiceReply.spokenText(m), "Soll ich?\nOptionen: Ja, Nein.")
        let card = try msg("a2", extra: ["presentation": ["type": "something-new"]])
        XCTAssertEqual(VoiceReply.spokenText(card), "Ich habe dir eine Karte in den Chat gelegt.")
    }

    func testPlainStripsMarkdown() {
        let md = """
        # Titel
        Das ist **fett**, _kursiv_ und `code` mit [Link](https://x.de).
        - Punkt eins
        1. Erstens
        ```
        let x = 1
        ```
        Siehe https://example.com/a?b=1 dazu.
        """
        XCTAssertEqual(VoiceReply.plain(md), """
        Titel.
        Das ist fett, kursiv und code mit Link.
        Punkt eins
        Erstens
        Code steht im Chat.
        Siehe Link dazu.
        """)
    }
}
