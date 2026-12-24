import XCTest
@testable import AppLogic

final class TurnHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_131_600)

    private func turn(
        gate: String = "3", hoursAgo: Double = 5, minutes: Double?, dueAfter: Double? = nil, reason: DelayReason? = nil
    ) -> TurnaroundRecord {
        let onBlock = now.addingTimeInterval(-hoursAgo * 3600)
        var record = TurnaroundRecord(gate: gate, onBlock: onBlock, targetMinutes: 40)
        record.offBlock = minutes.map { onBlock.addingTimeInterval($0 * 60) }
        record.scheduledDeparture = dueAfter.map { onBlock.addingTimeInterval($0 * 60) }
        record.delayReason = reason
        return record
    }

    func testAddsUp() {
        let history = TurnHistory(records: [
            turn(minutes: 30, dueAfter: 35),
            turn(minutes: 50, dueAfter: 40, reason: .fuel),
            turn(minutes: 60, dueAfter: 40, reason: .fuel),
            turn(gate: "Gate 10", minutes: 45, dueAfter: 40, reason: .crew),
            turn(gate: "10", minutes: 42, dueAfter: 40),
            turn(minutes: nil, dueAfter: 1),                // still running
            turn(hoursAgo: 31 * 24, minutes: 20)            // too old
        ], now: now)
        XCTAssertEqual(history.turns, 5)
        XCTAssertEqual(history.typical, 45 * 60)
        XCTAssertEqual(history.onTarget, 1)
        XCTAssertEqual(history.pushedOnTime, 1)
        XCTAssertEqual(history.withDeparture, 5)
        XCTAssertEqual(history.reasons.map(\.reason), [.fuel, .crew])
        XCTAssertEqual(history.lateWithoutReason, 1)
        XCTAssertEqual(history.gates.map(\.gate), ["3", "10"])
    }

    func testOvernightAircraftDoesNotSkewTypicalTurn() {
        let history = TurnHistory(records: [turn(hoursAgo: 20, minutes: 600), turn(minutes: 40)], now: now)
        XCTAssertEqual(history.turns, 2)
        XCTAssertEqual(history.typical, 40 * 60)
    }

    func testMinutesLate() {
        XCTAssertNil(turn(minutes: 40.9, dueAfter: 40).minutesLate())
        XCTAssertEqual(turn(minutes: 41, dueAfter: 40).minutesLate(), 1)
        XCTAssertNil(turn(minutes: 90).minutesLate())
        XCTAssertEqual(turn(hoursAgo: 1, minutes: nil, dueAfter: 50).minutesLate(at: now), 10)
    }

    /// Turns saved by the version before delay reasons must still load.
    func testLoadsOlderAndNewerSavedTurns() throws {
        let old = #"{"id":"6F1B1C1E-0000-4000-8000-000000000001","gate":"3","onBlock":0,"targetMinutes":40}"#
        let record = try JSONDecoder().decode(TurnaroundRecord.self, from: Data(old.utf8))
        XCTAssertNil(record.delayReason)
        let newer = old.replacingOccurrences(of: "}", with: #","delay":"somethingNew"}"#)
        XCTAssertNil(try JSONDecoder().decode(TurnaroundRecord.self, from: Data(newer.utf8)).delayReason)
    }

    func testNothingSaved() {
        XCTAssertNil(TurnHistory(records: [], now: now).typical)
    }
}
