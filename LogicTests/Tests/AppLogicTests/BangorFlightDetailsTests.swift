import XCTest
@testable import AppLogic

/// Shapes and values from Delta 5151's page on December 26, 2026, when both
/// halves were cancelled while the Bangor board still said "ON TIME".
final class BangorFlightDetailsTests: XCTestCase {
    private func airport(_ code: String, gate: String? = nil) -> [String: Any] {
        ["fs": code, "iata": code, "gate": gate as Any]
    }

    private func leg(_ from: String, _ to: String, day: Int, id: String) -> [String: Any] {
        [
            "departureAirport": airport(from), "arrivalAirport": airport(to),
            "url": "/flight-tracker/DL/5151?year=2026&month=12&date=\(day)&flightId=\(id)"
        ]
    }

    private var tracker: [String: Any] {
        [
            "flight": ["departureAirport": airport("BGR"), "arrivalAirport": airport("JFK")],
            "otherDays": [
                ["flights": [leg("JFK", "BGR", day: 23, id: "1"), leg("BGR", "JFK", day: 23, id: "2")]],
                ["flights": [leg("JFK", "BGR", day: 26, id: "3"), leg("BGR", "JFK", day: 26, id: "4")]]
            ]
        ]
    }

    func testFindsTheHalfThatMatchesTheCard() {
        func leg(_ isArrival: Bool, day: Int) -> BangorFlightDetails.Leg {
            BangorFlightDetails.leg(in: tracker, isArrival: isArrival, year: 2026, month: 12, day: day)
        }
        XCTAssertEqual(leg(true, day: 26), .page(flightId: "3"))
        XCTAssertEqual(leg(false, day: 26), .shown)
        XCTAssertEqual(leg(true, day: 25), .missing)
        // "otherDays" is an empty string when FlightStats knows no flights.
        XCTAssertEqual(
            BangorFlightDetails.leg(in: ["otherDays": ""], isArrival: true, year: 2026, month: 12, day: 26), .missing
        )
    }

    func testReadsGatesTimesAndPlane() {
        let details = BangorFlightDetails(flight: [
            "departureAirport": airport("JFK", gate: "A9"), "arrivalAirport": airport("BGR", gate: "5"),
            "additionalFlightInfo": ["equipment": ["iata": "CR9", "name": "Canadair Regional Jet 900"]],
            "positional": ["flexTrack": ["tailNumber": "n826sk"]],
            "flightNote": ["canceled": false],
            "schedule": [
                "scheduledDepartureUTC": "2026-12-24T18:06:00.000Z",
                "estimatedActualDepartureUTC": "2026-12-24T19:56:00.000Z",
                "estimatedActualDepartureTitle": "Actual", "estimatedActualDepartureRunway": false,
                "estimatedActualArrivalUTC": "2026-12-24T21:35:00.000Z",
                "estimatedActualArrivalTitle": "Estimated", "estimatedActualArrivalRunway": true
            ]
        ])
        XCTAssertEqual(details.tailNumber, "N826SK")
        XCTAssertEqual(details.arrivalGate, "5")
        XCTAssertEqual(details.departure?.gate, "A9")
        XCTAssertEqual(details.departure?.isActual, true)
        XCTAssertEqual(details.arrival?.isRunwayTime, true)
        XCTAssertEqual(details.arrival?.isActual, false)
        XCTAssertFalse(details.isCancelled)
    }

    func testCancelledFlightHasNoArrivalTime() {
        let details = BangorFlightDetails(flight: [
            "flightNote": ["canceled": true],
            "schedule": ["estimatedActualArrivalUTC": "2026-12-26T20:35:00.000Z"]
        ])
        XCTAssertTrue(details.isCancelled)
        XCTAssertNil(details.arrival)
    }
}
