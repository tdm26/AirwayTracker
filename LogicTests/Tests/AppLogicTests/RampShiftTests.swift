import XCTest
@testable import AppLogic

final class RampShiftTests: XCTestCase {
    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    func testDayShiftOpensThirtyMinutesEarly() throws {
        let shift = RampShift() // 4:00 AM to 12:30 PM
        let window = shift.window(around: try date("2026-12-24T08:00:00-05:00"))
        XCTAssertEqual(window.start, try date("2026-12-24T03:30:00-05:00"))
        XCTAssertEqual(window.end, try date("2026-12-24T12:30:00-05:00"))
        XCTAssertFalse(shift.isOnShift(at: try date("2026-12-24T03:45:00-05:00")))
        XCTAssertTrue(shift.isOnShift(at: try date("2026-12-24T04:00:00-05:00")))
    }

    func testOvernightShiftStillRunningAfterMidnight() throws {
        let shift = RampShift(startMinutes: 20 * 60, endMinutes: 4 * 60)
        let window = shift.window(around: try date("2026-12-25T02:00:00-05:00"))
        XCTAssertEqual(window.end, try date("2026-12-25T04:00:00-05:00"))
        XCTAssertEqual(window.start, try date("2026-12-24T19:30:00-05:00"))
    }

    /// Clocks go forward at 2 AM on March 14, 2027 in Maine.
    func testShiftKeepsItsClockTimeWhenClocksChange() throws {
        let window = RampShift().window(around: try date("2027-03-14T01:00:00-05:00"))
        XCTAssertEqual(window.start, try date("2027-03-14T03:30:00-04:00"))
        XCTAssertEqual(window.end, try date("2027-03-14T12:30:00-04:00"))
    }

    func testDaysOffAreSkipped() throws {
        var shift = RampShift()
        shift.workdays = [2, 3] // Monday, Tuesday. December 24, 2026 is a Thursday.
        let now = try date("2026-12-24T08:00:00-05:00")
        XCTAssertFalse(shift.isOnShift(at: now))
        XCTAssertEqual(shift.window(around: now).end, try date("2026-12-28T12:30:00-05:00"))
        XCTAssertEqual(shift.latest(at: now).start, try date("2026-12-22T04:00:00-05:00"))
    }

    func testOvernightShiftFromLastWorkdayRunsIntoTheDayOff() throws {
        var shift = RampShift(startMinutes: 20 * 60, endMinutes: 4 * 60)
        shift.workdays = [5] // Thursday
        XCTAssertTrue(shift.isOnShift(at: try date("2026-12-25T02:00:00-05:00")))
        XCTAssertFalse(shift.isOnShift(at: try date("2026-12-25T21:00:00-05:00")))
    }

    func testLatestIsTheShiftThatJustEnded() throws {
        XCTAssertEqual(RampShift().latest(at: try date("2026-12-24T14:00:00-05:00")).end,
                       try date("2026-12-24T12:30:00-05:00"))
    }

    func testShiftSavedByOlderVersionLoads() throws {
        let old = Data(#"{"startMinutes":300,"endMinutes":800,"gates":["3"],"includeTracked":true}"#.utf8)
        let shift = try JSONDecoder().decode(RampShift.self, from: old)
        XCTAssertNil(shift.workdays)
        XCTAssertTrue(shift.coversGate("Gate 3"))
        XCTAssertFalse(shift.coversGate("4"))
    }
}
