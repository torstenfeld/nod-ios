import XCTest
@testable import NodKit

final class SSETests: XCTestCase {
    func testParsesRefreshAndDelta() {
        var p = SSEParser()
        let events = p.feed("""
        data: {"type":"refresh"}\n\ndata: {"type":"delta","threadId":"t","turnId":"u","text":"Hi","streamId":"s","done":false}\n\n
        """)
        XCTAssertEqual(events, [.refresh, .delta(Delta(threadId: "t", turnId: "u", text: "Hi", streamId: "s", done: false))])
    }

    func testIgnoresKeepalive() {
        var p = SSEParser()
        XCTAssertEqual(p.feed(": keepalive\n\ndata: {\"type\":\"trace\",\"turnId\":\"x\"}\n\n"), [.trace(turnId: "x")])
    }

    func testHandlesChunkSplitMidLine() {
        var p = SSEParser()
        XCTAssertEqual(p.feed("data: {\"type\":\"wor"), [])
        XCTAssertEqual(p.feed("king\"}\n"), [])
        XCTAssertEqual(p.feed("\n"), [.working])
    }

    func testUnknownTypeBecomesUnknown() {
        var p = SSEParser()
        XCTAssertEqual(p.feed("data: {\"type\":\"zzz\"}\n\ndata: {nope\n\n"), [.unknown("{\"type\":\"zzz\"}"), .unknown("{nope")])
    }

    func testBackoffCapsAt30s() {
        let b = BackoffPolicy()
        XCTAssertEqual((0..<7).map { b.delay(attempt: $0) }, [1, 2, 4, 8, 16, 30, 30].map { Duration.seconds($0) })
        XCTAssertEqual(b.delay(attempt: 500), .seconds(30))
    }
}
