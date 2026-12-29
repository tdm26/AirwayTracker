import XCTest
@testable import AppLogic

/// The Bangor board's heading as it was from December 25 to at least the 29th.
final class BoardFreshnessTests: XCTestCase {
    private let heading = "<b>Bangor International Airport as of Friday, December 25, 2026 at 11:09&nbsp;PM</b>"

    func testReadsWhenTheBoardWasWritten() {
        // 11:09 PM in Bangor is 04:09 UTC the next day.
        XCTAssertEqual(BoardFreshness.updatedAt(heading), ISO8601DateFormatter().date(from: "2026-12-26T04:09:00Z"))
        XCTAssertNil(BoardFreshness.updatedAt("Below are Arriving Flights for Tomorrow - 12/26/2026"))
    }

    func testIsStaleAfterTwoHours() {
        let written = BoardFreshness.updatedAt(heading)!
        XCTAssertFalse(BoardFreshness.isStale(updatedAt: written, now: written.addingTimeInterval(20 * 60)))
        XCTAssertTrue(BoardFreshness.isStale(updatedAt: written, now: written.addingTimeInterval(3 * 3600)))
        XCTAssertFalse(BoardFreshness.isStale(updatedAt: nil, now: written))
    }
}
