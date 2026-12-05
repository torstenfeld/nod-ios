import XCTest
@testable import NodKit

final class VoiceLoopTests: XCTestCase {
    func testFullTurn() {
        var v = VoiceLoop()
        XCTAssertEqual(v.handle(.start), [.startRecognizer])
        XCTAssertEqual(v.state, .listening)
        XCTAssertEqual(v.handle(.partial("hallo nod")), [])
        XCTAssertEqual(v.state, .hearing(partial: "hallo nod"))
        XCTAssertEqual(v.handle(.silence(.milliseconds(1300))), [.stopRecognizer, .send("hallo nod")])
        XCTAssertEqual(v.state, .sending("hallo nod"))
        XCTAssertEqual(v.handle(.sent(turnId: "t1")), [])
        XCTAssertEqual(v.state, .waiting(turnId: "t1"))
        XCTAssertEqual(v.handle(.replyArrived(messageId: "m1", text: "Moin")), [.speak("Moin")])
        XCTAssertEqual(v.state, .speaking(messageId: "m1"))
        XCTAssertEqual(v.handle(.speechFinished), [.startRecognizer])
        XCTAssertEqual(v.state, .listening)
    }

    func testFinalBehavesLikeSilence() {
        var v = VoiceLoop(state: .listening)
        XCTAssertEqual(v.handle(.final("ok")), [.stopRecognizer, .send("ok")])
        XCTAssertEqual(v.state, .sending("ok"))
    }

    func testShortSilenceDoesNotSend() {
        var v = VoiceLoop(state: .hearing(partial: "hallo"))
        XCTAssertEqual(v.handle(.silence(.milliseconds(500))), [])
        XCTAssertEqual(v.state, .hearing(partial: "hallo"))
    }

    func testEmptyUtteranceIsNotSent() {
        var v = VoiceLoop(state: .listening)
        XCTAssertEqual(v.handle(.partial("   ")), [])
        XCTAssertEqual(v.handle(.silence(.seconds(5))), [])
        XCTAssertEqual(v.handle(.final("  ")), [.startRecognizer])
        XCTAssertEqual(v.state, .listening)
        v.state = .hearing(partial: " ")
        XCTAssertEqual(v.handle(.silence(.seconds(5))), [])
    }

    func testStopFromAnyStateGoesIdle() {
        let states: [VoiceState] = [.listening, .hearing(partial: "a"), .sending("a"),
                                    .waiting(turnId: "t"), .speaking(messageId: "m"), .failed("x")]
        for s in states {
            var v = VoiceLoop(state: s)
            XCTAssertEqual(v.handle(.stop), [.stopRecognizer], "\(s)")
            XCTAssertEqual(v.state, .idle)
        }
        var v = VoiceLoop()
        XCTAssertEqual(v.handle(.stop), [])
        XCTAssertEqual(v.state, .idle)
    }

    func testSendFailureSpeaksError() {
        var v = VoiceLoop(state: .sending("a"))
        XCTAssertEqual(v.handle(.sendFailed("offline")), [.speak("Nicht gesendet: offline")])
        XCTAssertEqual(v.state, .failed("offline"))
        XCTAssertEqual(v.handle(.speechFinished), [.startRecognizer])
        XCTAssertEqual(v.state, .listening)
    }

    func testAudioReplyPlaysArtifact() {
        var v = VoiceLoop(state: .waiting(turnId: "t"))
        XCTAssertEqual(v.handle(.audioReplyArrived(messageId: "m", artifactId: "a1")), [.playArtifact("a1")])
        XCTAssertEqual(v.state, .speaking(messageId: "m"))
    }

    func testIrrelevantInputIgnored() {
        var v = VoiceLoop()
        for i: VoiceInput in [.partial("x"), .silence(.seconds(5)), .sent(turnId: "t"),
                              .replyArrived(messageId: "m", text: "x"), .speechFinished] {
            XCTAssertEqual(v.handle(i), [])
            XCTAssertEqual(v.state, .idle)
        }
        v.state = .waiting(turnId: "t")
        XCTAssertEqual(v.handle(.start), [])
        XCTAssertEqual(v.handle(.speechFinished), [])
        XCTAssertEqual(v.state, .waiting(turnId: "t"))
    }

    func testBlankReplyReturnsToListening() {
        var v = VoiceLoop(state: .waiting(turnId: "t"))
        XCTAssertEqual(v.handle(.replyArrived(messageId: "m", text: "  ")), [.startRecognizer])
        XCTAssertEqual(v.state, .listening)
    }

    func testBlankFinalUsesPartial() {
        var v = VoiceLoop(state: .hearing(partial: "hallo"))
        XCTAssertEqual(v.handle(.final("")), [.stopRecognizer, .send("hallo")])
        XCTAssertEqual(v.state, .sending("hallo"))
    }

    func testBlankFinalWhileListeningRestartsRecognizer() {
        var v = VoiceLoop(state: .listening)
        XCTAssertEqual(v.handle(.final(" ")), [.startRecognizer])
        XCTAssertEqual(v.state, .listening)
    }
}
