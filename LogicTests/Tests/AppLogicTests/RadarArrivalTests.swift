import XCTest
@testable import AppLogic

final class RadarArrivalTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func minutes(_ value: Double) -> Date { now.addingTimeInterval(value * 60) }

    func testLandingEstimateAllowsForSlowingDown() {
        let straight = 100.0 / 450 * 3_600
        let estimate = LandingEstimate.seconds(
            distanceNM: 100, speedKnots: 450, altitudeFeet: 30_000, verticalRateFPM: -1_500
        )
        XCTAssertGreaterThan(estimate, straight + 4 * 60)
        XCTAssertLessThan(estimate, straight + 9 * 60)
    }

    func testClimbingPlaneIsNotTimedAtItsClimbSpeed() {
        let climbing = LandingEstimate.seconds(
            distanceNM: 400, speedKnots: 220, altitudeFeet: 6_000, verticalRateFPM: 2_000
        )
        XCTAssertLessThan(climbing, 75 * 60)
    }

    func testSlowPlaneKeepsItsOwnSpeed() {
        let estimate = LandingEstimate.seconds(
            distanceNM: 10, speedKnots: 100, altitudeFeet: 2_000, verticalRateFPM: 0
        )
        XCTAssertEqual(estimate, 360, accuracy: 1)
    }

    func testLastLandingTimeSurvivesLostContact() {
        var memory = RadarArrivalMemory()
        memory.noteInFlight(landing: minutes(20), distanceNM: 90, now: now)
        XCTAssertEqual(memory.estimate(now: minutes(10)), .expected(minutes(20)))
        // Lost far out and overdue: it may have diverted, so claim nothing.
        XCTAssertNil(memory.estimate(now: minutes(25)))
    }

    func testPlaneLostOnShortFinalCountsAsLanded() {
        var memory = RadarArrivalMemory()
        memory.noteInFlight(landing: minutes(3), distanceNM: 6, now: now)
        XCTAssertEqual(memory.estimate(now: minutes(5)), .landed(minutes(3), seen: false))
    }

    func testParkedPlaneUsesTheTimeItWasDue() {
        var memory = RadarArrivalMemory()
        XCTAssertTrue(memory.noteLanded(speedKnots: 0, published: minutes(-40), now: now))
        XCTAssertEqual(memory.landedAt, minutes(-40))

        var rolling = RadarArrivalMemory()
        XCTAssertTrue(rolling.noteLanded(speedKnots: 90, published: minutes(-40), now: now))
        XCTAssertEqual(rolling.landedAt, now)
    }

    func testPlaneParkedHoursEarlyHasNotFlownThisFlight() {
        var memory = RadarArrivalMemory()
        XCTAssertFalse(memory.noteLanded(speedKnots: 0, published: minutes(300), now: now))
        XCTAssertNil(memory.landedAt)
    }

    func testGoAroundClearsTheLandingButTheNextDepartureDoesNot() {
        var memory = RadarArrivalMemory()
        _ = memory.noteLanded(speedKnots: 120, published: nil, now: now)
        memory.noteInFlight(landing: minutes(9), distanceNM: 4, now: minutes(1))
        XCTAssertNil(memory.landedAt)

        _ = memory.noteLanded(speedKnots: 120, published: nil, now: minutes(9))
        memory.noteInFlight(landing: minutes(60), distanceNM: 5, now: minutes(50))
        XCTAssertEqual(memory.landedAt, minutes(9))
    }

    func testPlaneWaitingAtOriginGivesAnEarliestLanding() {
        var memory = RadarArrivalMemory()
        memory.noteWaitingAtOrigin(flightTime: 3_600, taxiOut: 12 * 60, isTaxiing: false, now: now)
        XCTAssertEqual(memory.estimate(now: now), .notBefore(minutes(72)))
        XCTAssertNil(memory.estimate(now: minutes(6)))

        memory.noteInFlight(landing: minutes(70), distanceNM: 300, now: minutes(12))
        XCTAssertEqual(memory.estimate(now: minutes(12)), .expected(minutes(70)))
    }
}

final class FAAAirportEventTests: XCTestCase {
    func testOnlyDelaysThatHoldTheFlightAreShown() {
        let events = [
            FAAAirportEvent(airport: "PHL", kind: .departureDelay, detail: "16–30m"),
            FAAAirportEvent(airport: "PHL", kind: .groundStop, detail: "Thunderstorms"),
            FAAAirportEvent(airport: "ATL", kind: .groundStop, detail: "Volume")
        ]
        let inbound = FAAAirportEvent.affecting(from: "PHL", to: "BGR", in: events)
        XCTAssertEqual(inbound.map(\.kind), [.departureDelay])
        let outbound = FAAAirportEvent.affecting(from: "BGR", to: "PHL", in: events)
        XCTAssertEqual(outbound.map(\.kind), [.groundStop])
    }
}

final class EarlierTripTests: XCTestCase {
    func testPlaneOnAnEarlierTripPushesTheLandingBack() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var memory = RadarArrivalMemory()
        memory.noteFlyingToOrigin(timeToOrigin: 20 * 60, flightTime: 60 * 60, taxiOut: 12 * 60, now: now)
        XCTAssertEqual(memory.landsAtOrigin(now: now), now.addingTimeInterval(20 * 60))
        // 20 min to the origin, 30 on the ground, 12 taxiing out, 60 in the air.
        XCTAssertEqual(memory.estimate(now: now), .notBefore(now.addingTimeInterval(122 * 60)))

        memory.noteWaitingAtOrigin(flightTime: 60 * 60, taxiOut: 12 * 60, isTaxiing: false, now: now.addingTimeInterval(21 * 60))
        XCTAssertNil(memory.landsAtOrigin(now: now.addingTimeInterval(21 * 60)))
    }
}

final class ApproachPathTests: XCTestCase {
    /// Miles to fly into Bangor's runway 15 (true course 134).
    private func miles(_ latitude: Double, _ longitude: Double, track: Double) -> Double {
        LandingEstimate.milesToFly(
            latitude: latitude, longitude: longitude, trackDegrees: track,
            airportLatitude: 44.8074, airportLongitude: -68.8281, runwayCourse: 134
        )
    }

    func testPlaneFromTheSouthwestGoesAroundToTheRunway() {
        // 40 NM southwest of the airport, landing toward the southeast.
        XCTAssertEqual(miles(44.342, -69.464, track: 42), 54, accuracy: 3)
    }

    func testPlaneLinedUpFliesStraightIn() {
        XCTAssertEqual(miles(44.924, -68.998, track: 134), 10, accuracy: 0.3)
    }

    func testPlaneComingFromTheRunwaySideAddsNothing() {
        XCTAssertEqual(miles(45.270, -69.506, track: 134), 40, accuracy: 1)
    }

    func testHeadwindSlowsTheLastMiles() {
        XCTAssertEqual(LandingEstimate.finalSpeed(runwayCourse: 134, windDirection: 134, windKnots: 30), 120, accuracy: 0.1)
        XCTAssertEqual(LandingEstimate.finalSpeed(runwayCourse: 134, windDirection: 314, windKnots: 30), 150, accuracy: 0.1)
        XCTAssertEqual(LandingEstimate.finalSpeed(runwayCourse: 134, windDirection: nil, windKnots: nil), 150)
    }
}

final class GoAroundTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Seconds, miles from the airport, feet above the field.
    private func fly(_ track: [(Double, Double, Double)]) -> RadarArrivalMemory {
        var memory = RadarArrivalMemory()
        for (seconds, miles, feet) in track {
            memory.noteHeight(feetAboveField: feet, distanceNM: miles, now: now.addingTimeInterval(seconds))
        }
        return memory
    }

    func testRecordedGoAroundAtBangorIsNoticed() {
        // Delta 5151 from New York on December 24, 2026.
        var memory = fly([(0, 5.6, 1_533), (46, 4.3, 1_133), (90, 2.9, 658), (136, 1.5, 183), (181, 0.2, 2_433)])
        XCTAssertTrue(memory.isGoingAround(now: now.addingTimeInterval(200)))
        _ = memory.noteLanded(speedKnots: 90, published: nil, now: now.addingTimeInterval(1_200))
        XCTAssertFalse(memory.isGoingAround(now: now.addingTimeInterval(1_201)))
    }

    func testNormalLandingIsNotAGoAround() {
        let memory = fly([(0, 5.6, 1_533), (46, 4.3, 1_133), (90, 2.9, 658), (136, 1.5, 183), (170, 0.3, 0)])
        XCTAssertFalse(memory.isGoingAround(now: now.addingTimeInterval(200)))
    }

    func testDepartureLongAfterAnUnseenLandingIsNotAGoAround() {
        let memory = fly([(0, 1.5, 183), (2_400, 2, 1_800)])
        XCTAssertFalse(memory.isGoingAround(now: now.addingTimeInterval(2_410)))
    }
}
