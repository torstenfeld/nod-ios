import XCTest
@testable import NodKit

final class DeafSessionsTests: XCTestCase {
    func testTwoLoudSessionsWithoutWordsTripTheFallback() {
        var d = DeafSessions()
        XCTAssertFalse(d.sessionEnded(duration: 9, loudTicks: 20, heardWords: false))
        XCTAssertTrue(d.sessionEnded(duration: 9, loudTicks: 20, heardWords: false))
    }

    func testWordsResetTheCount() {
        var d = DeafSessions()
        XCTAssertFalse(d.sessionEnded(duration: 9, loudTicks: 20, heardWords: false))
        XCTAssertFalse(d.sessionEnded(duration: 3, loudTicks: 20, heardWords: true))
        XCTAssertFalse(d.sessionEnded(duration: 9, loudTicks: 20, heardWords: false))
    }

    func testShortOrQuietSessionsDoNotCount() {
        var d = DeafSessions()
        XCTAssertFalse(d.sessionEnded(duration: 5, loudTicks: 50, heardWords: false))
        XCTAssertFalse(d.sessionEnded(duration: 50, loudTicks: 2, heardWords: false))
        XCTAssertFalse(d.sessionEnded(duration: 9, loudTicks: 20, heardWords: false))
        XCTAssertTrue(d.sessionEnded(duration: 9, loudTicks: 20, heardWords: false))
    }
}
