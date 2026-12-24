//
//  RadarArrival.swift
//  Airwaytracker
//
//  Works out landing times from live radar alone, so an inbound flight needs
//  the schedule sites less:
//    - LandingEstimate turns distance and speed into minutes to touchdown,
//      allowing for the slow climb out and the slow-down on the way in.
//    - RadarArrivalMemory remembers a flight between radar contacts: the last
//      good landing time when coverage drops, the moment it really landed,
//      and how late it must be when it's still on the ground at its origin.
//

import Foundation

enum LandingEstimate {
    /// Typical speeds over the ground on the way down, fitted to 19 landings at
    /// Los Angeles and 4 at Bangor: final approach (before any headwind), then
    /// out to 25 miles from landing, then out to 60.
    static let approachKnots = 150.0
    private static let arrivalKnots = 200.0
    private static let descentKnots = 280.0
    private static let arrivalMiles = 25.0
    private static let descentMiles = 60.0
    private static let cruiseKnots = 420.0

    /// Planes join the line to the runway about this far out.
    private static let joinMiles = 12.0

    /// Miles left to fly: out to where planes line up with the runway, then
    /// down to it. A plane landing toward the way it came from flies straight
    /// in; one landing the other way first has to go around the airport.
    static func milesToFly(
        latitude: Double, longitude: Double, trackDegrees: Double?,
        airportLatitude: Double, airportLongitude: Double,
        runwayCourse: Double
    ) -> Double {
        // Flat map centred on the airport, in nautical miles; plenty exact here.
        let east = (longitude - airportLongitude) * 60 * cos(airportLatitude * .pi / 180)
        let north = (latitude - airportLatitude) * 60
        let distance = hypot(east, north)

        let outbound = (runwayCourse + 180) * .pi / 180
        let bearingOut = atan2(east, north)
        let offCentre = abs(angle(bearingOut - outbound))
        let isLinedUp = trackDegrees.map { abs(angle(($0 - runwayCourse) * .pi / 180)) <= .pi / 4 } ?? false
        if distance <= joinMiles + 3, offCentre <= 25 * .pi / 180, isLinedUp { return distance }

        let toJoin = hypot(east - joinMiles * sin(outbound), north - joinMiles * cos(outbound))
        return toJoin + joinMiles
    }

    /// How fast planes come down the last miles, slowed by the headwind.
    static func finalSpeed(runwayCourse: Double, windDirection: Int?, windKnots: Int?) -> Double {
        guard let windDirection, let windKnots else { return approachKnots }
        let headwind = Double(windKnots) * cos((Double(windDirection) - runwayCourse) * .pi / 180)
        return max(90, approachKnots - max(0, headwind))
    }

    private static func angle(_ radians: Double) -> Double {
        atan2(sin(radians), cos(radians))
    }

    /// Seconds until touchdown for a plane with `distanceNM` left to fly.
    /// A plane that's still climbing is assumed to speed up.
    static func seconds(
        distanceNM: Double,
        speedKnots: Double?,
        altitudeFeet: Double?,
        verticalRateFPM: Double?,
        finalKnots: Double = approachKnots
    ) -> TimeInterval {
        var remaining = max(0, distanceNM)
        let reported = speedKnots.flatMap { $0 > 60 ? $0 : nil }
        let isClimbing = (verticalRateFPM ?? 0) > 400 && (altitudeFeet ?? 0) < 30_000 && remaining > descentMiles
        let cruise = isClimbing ? max(reported ?? 0, cruiseKnots) : (reported ?? cruiseKnots)

        // From the runway outwards. Slower planes keep their own speed.
        var hours = 0.0
        let stretches = [(joinMiles, finalKnots), (arrivalMiles - joinMiles, arrivalKnots),
                         (descentMiles - arrivalMiles, descentKnots)]
        for (miles, knots) in stretches {
            let flown = min(remaining, miles)
            hours += flown / min(knots, cruise)
            remaining -= flown
        }
        hours += remaining / cruise
        return hours * 3_600
    }
}

/// What radar last knew about an inbound flight.
enum RadarArrivalEstimate: Equatable {
    /// Lost from radar on the way in; the last landing time still holds.
    case expected(Date)
    /// Touched down. `seen` is false when it was lost on short final instead.
    case landed(Date, seen: Bool)
    /// Still on the ground at its origin, so it can't land before this.
    case notBefore(Date)
}

struct RadarArrivalMemory: Equatable {
    /// How long a landing time is trusted after radar loses the plane.
    static let lostContactLifetime: TimeInterval = 60 * 60
    /// Gate to takeoff where the route's own usual time isn't known.
    static let taxiOutTime: TimeInterval = 15 * 60

    /// Flights rarely land this long before the published time.
    static let earliestArrival: TimeInterval = 45 * 60

    /// Unloading and loading a regional jet between trips, at its quickest.
    static let quickTurn: TimeInterval = 30 * 60

    private(set) var landedAt: Date?
    private var expected: (landing: Date, seenAt: Date, distanceNM: Double)?
    private var waiting: (landing: Date, seenAt: Date)?
    private var lowest: (feet: Double, seenAt: Date)?
    private var wentAroundAt: Date?
    private var earlierTrip: (landsAtOrigin: Date, seenAt: Date)?

    static func == (lhs: RadarArrivalMemory, rhs: RadarArrivalMemory) -> Bool {
        lhs.landedAt == rhs.landedAt
            && lhs.expected?.landing == rhs.expected?.landing
            && lhs.wentAroundAt == rhs.wentAroundAt
            && lhs.waiting?.landing == rhs.waiting?.landing
            && lhs.earlierTrip?.landsAtOrigin == rhs.earlierTrip?.landsAtOrigin
    }

    /// Nothing turns around this fast, so a plane back in the air sooner than
    /// this went around instead of landing.
    static let shortestTurnaround: TimeInterval = 15 * 60

    mutating func noteInFlight(landing: Date, distanceNM: Double, now: Date) {
        if let landedAt {
            // Later than that, it's the same plane leaving on its next flight.
            guard now.timeIntervalSince(landedAt) < Self.shortestTurnaround else { return }
            self.landedAt = nil
        }
        expected = (landing, now, distanceNM)
        waiting = nil
        earlierTrip = nil
    }

    /// The plane is on the ground here. Unless radar caught the landing itself,
    /// the time comes from the last estimate, then the published time.
    /// False when it's here too early to have flown this flight yet.
    mutating func noteLanded(speedKnots: Double?, published: Date?, now: Date) -> Bool {
        guard landedAt == nil else { return true }
        if expected == nil, let published, published.timeIntervalSince(now) > Self.earliestArrival {
            return false
        }
        let justSeenFlying = expected.map { now.timeIntervalSince($0.seenAt) <= 90 } ?? false
        if justSeenFlying || (speedKnots ?? 0) > 40 {
            landedAt = now
        } else {
            landedAt = min(expected?.landing ?? published ?? now, now)
        }
        return true
    }

    /// The plane is parked or taxiing at its origin, `flightTime` from landing.
    mutating func noteWaitingAtOrigin(flightTime: TimeInterval, taxiOut: TimeInterval, isTaxiing: Bool, now: Date) {
        guard landedAt == nil, expected == nil else { return }
        let taxi = isTaxiing ? taxiOut / 2 : taxiOut
        waiting = (now.addingTimeInterval(taxi + flightTime), now)
        earlierTrip = nil
    }

    /// The plane is still flying its earlier trip into this flight's origin.
    mutating func noteFlyingToOrigin(timeToOrigin: TimeInterval, flightTime: TimeInterval, taxiOut: TimeInterval, now: Date) {
        guard landedAt == nil, expected == nil else { return }
        let landsAtOrigin = now.addingTimeInterval(timeToOrigin)
        earlierTrip = (landsAtOrigin, now)
        waiting = (landsAtOrigin.addingTimeInterval(Self.quickTurn + taxiOut + flightTime), now)
    }

    /// Watches the last miles for a plane that came down to land and climbed
    /// away again.
    mutating func noteHeight(feetAboveField: Double, distanceNM: Double, now: Date) {
        guard landedAt == nil else { return }
        if let lowest, now.timeIntervalSince(lowest.seenAt) <= 5 * 60, feetAboveField >= lowest.feet + 700 {
            wentAroundAt = now
            self.lowest = nil
        } else if distanceNM <= 4, feetAboveField < 1_500 {
            if feetAboveField <= lowest?.feet ?? .infinity || now.timeIntervalSince(lowest?.seenAt ?? now) > 5 * 60 {
                lowest = (feetAboveField, now)
            }
        }
    }

    /// Broke off its landing and hasn't landed yet.
    func isGoingAround(now: Date) -> Bool {
        guard landedAt == nil, let wentAroundAt else { return false }
        return now.timeIntervalSince(wentAroundAt) <= 40 * 60
    }

    /// When the plane lands at the origin, while it's still on its way there.
    func landsAtOrigin(now: Date) -> Date? {
        guard let earlierTrip, now.timeIntervalSince(earlierTrip.seenAt) <= 5 * 60 else { return nil }
        return earlierTrip.landsAtOrigin
    }

    /// The best radar-based answer when there's no live position right now.
    func estimate(now: Date) -> RadarArrivalEstimate? {
        if let landedAt { return .landed(landedAt, seen: true) }

        if let expected, now.timeIntervalSince(expected.seenAt) <= Self.lostContactLifetime {
            let overdue = now.timeIntervalSince(expected.landing)
            if overdue < 60 { return .expected(expected.landing) }
            // Small airports often lose a plane on short final. Lost any
            // farther out than that, an overdue plane may have diverted.
            return expected.distanceNM <= 10 ? .landed(expected.landing, seen: false) : nil
        }

        if let waiting, now.timeIntervalSince(waiting.seenAt) <= 5 * 60 {
            return .notBefore(waiting.landing)
        }
        return nil
    }
}

/// Radar memory for each flight card, kept while the app is open even when a
/// card scrolls away. Not observed: cards already refresh on their own.
@MainActor
final class RadarArrivalLog {
    static let shared = RadarArrivalLog()

    private var flights: [String: RadarArrivalMemory] = [:]
    private var runway: (name: String, seenAt: Date)?

    /// A plane is lined up to land on this runway, so the next ones likely will too.
    func noteRunway(_ name: String, now: Date) {
        runway = (name, now)
    }

    /// The runway planes were last seen landing on, for an hour.
    func recentRunway(now: Date) -> String? {
        runway.flatMap { now.timeIntervalSince($0.seenAt) <= 60 * 60 ? $0.name : nil }
    }

    subscript(trackID: String) -> RadarArrivalMemory {
        get { flights[trackID] ?? RadarArrivalMemory() }
        set { flights[trackID] = newValue }
    }
}
