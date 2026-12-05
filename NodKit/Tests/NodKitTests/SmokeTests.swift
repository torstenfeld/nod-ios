import XCTest
import NodKit

final class SmokeTests: XCTestCase {
    func testVersionIsPinned() {
        XCTAssertEqual(NodKit.pinnedServerVersion, "nod-v0.10.3-2-g4178ac0f")
    }
}
