import XCTest
@testable import AppLogic

final class PlannedTurnTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval((hour * 60 + minute) * 60))
    }

    private func arrival(_ label: String, gate: String?, due: Date, atGate: Date? = nil) -> PlannedTurn.Arrival {
        .init(id: label, label: label, gate: gate, scheduled: due, atGate: atGate ?? due)
    }

    private func departure(_ label: String, gate: String?, _ time: Date) -> PlannedTurn.Departure {
        .init(id: label, label: label, destination: "DCA", gate: gate, scheduled: time, departs: time)
    }

    /// January 1, 2027 at Bangor.
    func testPairsARealDay() {
        let turns = PlannedTurn.pair(
            arrivals: [
                arrival("AA 4351", gate: "4", due: at(12, 15)), arrival("AA 5800", gate: "3", due: at(12, 33)),
                arrival("AA 4620", gate: "4", due: at(15, 59)), arrival("AA 5939", gate: "3", due: at(17, 26)),
                arrival("AA 4679", gate: "4", due: at(23, 18))
            ],
            departures: [
                departure("AA 4351", gate: "4", at(12, 45)), departure("AA 5800", gate: "3", at(13, 5)),
                departure("AA 4634", gate: "4", at(16, 32)), departure("AA 5898", gate: "3", at(17, 51))
            ],
            target: 40 * 60
        )
        XCTAssertEqual(turns.mapValues(\.label), [
            "AA 4351": "AA 4351", "AA 5800": "AA 5800", "AA 4620": "AA 4634", "AA 5939": "AA 5898"
        ])
        // All are booked under 40 minutes, so on time none of them is a warning.
        XCTAssertTrue(turns.values.allSatisfy { $0.readyLate == nil })
        XCTAssertEqual(turns["AA 5939"]?.ground, 25 * 60)
    }

    func testLateArrivalIsTight() {
        let turns = PlannedTurn.pair(
            arrivals: [arrival("AA 4351", gate: "4", due: at(12, 15), atGate: at(13, 0))],
            departures: [departure("AA 4351", gate: "4", at(12, 45))], target: 40 * 60
        )
        XCTAssertEqual(turns["AA 4351"]?.ground, -15 * 60)
        XCTAssertEqual(turns["AA 4351"]?.readyLate, at(13, 30))
    }

    func testDelayedDepartureIsNotTight() {
        let out = PlannedTurn.Departure(id: "out", label: "AA 4351", destination: "DCA", gate: "4", scheduled: at(12, 45), departs: at(13, 30))
        let turns = PlannedTurn.pair(
            arrivals: [arrival("AA 4351", gate: "4", due: at(12, 15), atGate: at(13, 0))], departures: [out], target: 40 * 60
        )
        XCTAssertNil(turns["AA 4351"]?.readyLate)
    }

    func testAnEarlierPlanesDepartureIsNotTaken() {
        let turns = PlannedTurn.pair(
            arrivals: [arrival("AA 5939", gate: "3", due: at(14, 0))],
            departures: [departure("AA 5800", gate: "3", at(13, 5))], target: 40 * 60
        )
        XCTAssertTrue(turns.isEmpty)
    }
}
