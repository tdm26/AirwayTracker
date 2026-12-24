import Foundation
import XCTest
@testable import AppLogic

final class AircraftDatabaseTests: XCTestCase {
    private static let database = AircraftDatabase(
        url: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../Airwaytracker/Resources/AircraftDatabase.bin")
            .standardizedFileURL
    )
    private var database: AircraftDatabase { Self.database }

    func testFindsAnAircraftByTailAndByHex() {
        let record = database.record(registration: "N424YX")
        XCTAssertEqual(record?.hex, "a50cb7")
        XCTAssertEqual(record?.typeCode, "E75L")
        XCTAssertEqual(record?.yearBuilt, 2014)
        XCTAssertEqual(database.record(hex: "A50CB7"), record)
    }

    func testForeignTailWorksWithOrWithoutTheDash() {
        XCTAssertNotNil(database.record(registration: "C-GJZA"))
        XCTAssertEqual(database.record(registration: "C-GJZA"), database.record(registration: "CGJZA"))
    }

    func testNamesTheAirlineFlyingACallsign() {
        XCTAssertEqual(database.airlineName(callsign: "RPA4420 "), "Republic Airways")
        XCTAssertNil(database.airlineName(callsign: "N424YX"))
    }

    func testMissingFileIsHarmless() {
        let empty = AircraftDatabase(url: nil)
        XCTAssertNil(empty.record(hex: "a50cb7"))
        XCTAssertNil(empty.airlineName(callsign: "AAL1"))
    }

    func testUSTailToHex() {
        XCTAssertEqual(USRegistration.hex(for: "N1"), "a00001")
        XCTAssertEqual(USRegistration.hex(for: "N99999"), "adf7c7")
        for bad in ["N", "N0", "NX", "N12I", "N1ABC", "CGJZA"] {
            XCTAssertNil(USRegistration.hex(for: bad), bad)
        }
    }
}

final class RadarLimitTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testAdsbLolKeepsSomeRequestsForLookups() {
        var budget = RadarFeedBudget(feed: .adsbLol)
        var now = start
        func count(isRadar: Bool) -> Int {
            var used = 0
            while used < 1_000, budget.reserve(isRadar: isRadar, now: now) != nil {
                used += 1
                now += 2
            }
            return used
        }
        XCTAssertEqual(count(isRadar: true), 400)
        XCTAssertEqual(count(isRadar: false), 80)
        XCTAssertNotNil(budget.reserve(isRadar: true, now: start + 86_400), "a new day starts fresh")
    }

    func testNeverFasterThanOncePerSecond() {
        var budget = RadarFeedBudget(feed: .adsbFi)
        let slots = (0..<20).compactMap { _ in budget.reserve(isRadar: true, now: start) }
        XCTAssertLessThan(slots.count, 20, "a long queue is refused")
        for (one, next) in zip(slots, slots.dropFirst()) {
            XCTAssertGreaterThanOrEqual(next.timeIntervalSince(one), 1)
        }
    }

    func testWaitsAsLongAsTheFeedAsks() {
        var budget = RadarFeedBudget(feed: .adsbFi)
        budget.record(status: 429, retryAfter: 120, now: start)
        XCTAssertNil(budget.reserve(isRadar: false, now: start + 119))
        XCTAssertNotNil(budget.reserve(isRadar: false, now: start + 121))
    }

    func testPaidAppLeavesOutTheNonCommercialFeed() {
        XCTAssertEqual(RadarFeed.allowed(isPaidApp: true), [.adsbLol])
    }

    func testRegionalCallsigns() {
        XCTAssertTrue(RadioCallsigns.candidates(boardCode: "DL", flightNumber: "5123").contains("EDV5123"))
        XCTAssertEqual(RadioCallsigns.candidates(boardCode: "MX", flightNumber: "123"), ["MXY123"])
    }

    func testBoardTellsWhoARegionalFlightIsPaintedFor() {
        let partners = RegionalPartners()
        partners.update(board: [("AA", "4412"), ("DL", "5700"), ("UA", "3500"), ("AA", "3500"), ("G4", "10")])
        XCTAssertEqual(partners.airline(callsign: "RPA4412"), "AAL")
        XCTAssertEqual(partners.airline(callsign: "SKW5700 "), "DAL")
        XCTAssertNil(partners.airline(callsign: "RPA3500"), "two airlines use this number")
        XCTAssertNil(partners.airline(callsign: "RPA9999"))
        XCTAssertNil(partners.airline(callsign: "JIA4412"), "PSA only flies for American")
        XCTAssertNil(partners.airline(callsign: nil))
        partners.update(board: [])
        XCTAssertNil(partners.airline(callsign: "RPA4412"))
    }
}
