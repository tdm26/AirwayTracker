import XCTest
@testable import AppLogic

final class RouteHistoryTests: XCTestCase {
    private let history = RouteHistory.load(
        from: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../Airwaytracker/Resources/RouteHistory.json")
    )

    func testShippedFileHasEveryMainRoute() throws {
        let history = try XCTUnwrap(history)
        for airport in ["PHL", "DCA", "LGA", "EWR", "JFK", "ORD"] {
            for isArrival in [true, false] {
                let route = try XCTUnwrap(history.route(otherAirport: airport, isArrival: isArrival))
                XCTAssertTrue((30...200).contains(route.airMinutes ?? 0), airport)
                XCTAssertTrue((5...60).contains(route.taxiOutMinutes ?? 0), airport)
                XCTAssertTrue((0...100).contains(route.onTimePercent), airport)
            }
        }
    }

    func testFlightLookupIgnoresLeadingZerosAndOtherRoutes() throws {
        let history = try XCTUnwrap(history)
        let flight = history.flight(carrier: "DL", number: "05151", otherAirport: "JFK", isArrival: true)
        XCTAssertNotNil(flight)
        XCTAssertEqual(flight, history.flight(carrier: "DL", number: "5151", otherAirport: "JFK", isArrival: true))
        XCTAssertNil(history.flight(carrier: "DL", number: "5151", otherAirport: "PHL", isArrival: true))
    }

    func testMissingFileIsHarmless() {
        XCTAssertNil(RouteHistory.load(from: nil))
    }
}
