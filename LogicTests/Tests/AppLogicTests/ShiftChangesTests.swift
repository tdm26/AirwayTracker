import XCTest
@testable import AppLogic

final class ShiftChangesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_131_600)

    private func arrival(gate: String? = "4", in minutes: Double = 60, cancelled: Bool = false, isIn: Bool = false) -> ShiftChanges.Arrival {
        .init(id: "a", gate: gate, time: now.addingTimeInterval(minutes * 60), isCancelled: cancelled, isIn: isIn)
    }

    /// Feeds one look after another and returns what each would tell.
    private func tell(_ looks: ShiftChanges.Arrival...) -> [[ShiftChanges.Change]] {
        var known: [String: ShiftChanges.Known] = [:]
        return looks.map { ShiftChanges.update(&known, with: [$0], now: now)["a"] ?? [] }
    }

    func testFirstLookAndNoChangeAreQuiet() {
        XCTAssertEqual(tell(arrival(), arrival()), [[], []])
        XCTAssertEqual(tell(arrival(cancelled: true), arrival(cancelled: true)), [[], []])
    }

    func testGateChangeIsToldOnce() {
        XCTAssertEqual(tell(arrival(), arrival(gate: "3"), arrival(gate: "3")), [[], [.gate(from: "4", to: "3")], []])
    }

    func testFirstGateOrAMissingOneIsNotAChange() {
        XCTAssertEqual(tell(arrival(gate: nil), arrival(gate: "4"), arrival(gate: nil), arrival(gate: "4")), [[], [], [], []])
    }

    func testCancelledIsToldOnce() {
        XCTAssertEqual(tell(arrival(), arrival(cancelled: true), arrival(cancelled: true)), [[], [.cancelled], []])
    }

    func testSmallMovesAddUp() {
        XCTAssertEqual(tell(arrival(in: 60), arrival(in: 72), arrival(in: 85), arrival(in: 90)), [[], [], [.time(minutes: 25)], []])
        XCTAssertEqual(tell(arrival(in: 60), arrival(in: 35)), [[], [.time(minutes: -25)]])
    }

    func testNothingToTellOnceItIsIn() {
        XCTAssertEqual(tell(arrival(), arrival(gate: "3", in: -25, isIn: true)), [[], []])
    }
}
