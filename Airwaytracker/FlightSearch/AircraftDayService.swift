//
//  AircraftDayService.swift
//  Airwaytracker
//
//  "Where's my plane": everything one aircraft (by tail number) has flown in
//  the last day, leg by leg, from the free adsb.lol position history. Each
//  leg's radio callsign (JIA5477, PDT5898…) is turned back into a flight
//  number so its route and delay can be looked up on FlightStats.
//

import CoreLocation
import Foundation

/// One flight the aircraft flew (or is flying now).
struct AircraftLeg: Identifiable, Hashable {
    let id: Int
    let callsign: String?
    let takeoff: Date?
    let landing: Date?
    let takeoffCoordinate: CLLocationCoordinate2D?
    let landingCoordinate: CLLocationCoordinate2D?
    /// Still in the air right now.
    let isAirborne: Bool
    /// The leg's own flight looked up on FlightStats, when the callsign maps.
    var flight: FlightStatsFlight?
    /// Route from the callsign database when FlightStats didn't know it.
    var originCode: String?
    var destinationCode: String?

    var flightQuery: FlightNumberQuery? { FlightNumberQuery(callsign: callsign) }

    var routeText: String {
        let from = flight?.departure.code ?? originCode
        let to = flight?.arrival.code ?? destinationCode
        switch (from, to) {
        case let (from?, to?): return "\(from) → \(to)"
        case let (from?, nil): return "From \(from)"
        case let (nil, to?): return "To \(to)"
        default: return "Route unknown"
        }
    }

    static func == (lhs: AircraftLeg, rhs: AircraftLeg) -> Bool {
        lhs.id == rhs.id && lhs.landing == rhs.landing && lhs.isAirborne == rhs.isAirborne && lhs.flight == rhs.flight
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// An aircraft and its day.
struct AircraftDay {
    let registration: String
    let hex: String
    let typeName: String?
    let owner: String?
    let legs: [AircraftLeg]
    let lastSeen: Date?
    let lastPosition: CLLocationCoordinate2D?
}

@MainActor
final class AircraftDayService {
    static let shared = AircraftDayService()

    enum LookupError: LocalizedError {
        case unknownTail
        case noHistory

        var errorDescription: String? {
            switch self {
            case .unknownTail: return "That tail number isn't in the aircraft database."
            case .noHistory: return "No position history for this plane in the last day. It may be parked or out of receiver range."
            }
        }
    }

    private var cache: [String: (day: AircraftDay, at: Date)] = [:]

    /// The aircraft's last ~24 hours. Cached for 2 minutes.
    func day(for registration: String, lookUpFlights: Bool = true) async throws -> AircraftDay {
        let reg = registration.uppercased().filter { !$0.isWhitespace }
        if let cached = cache[reg], Date().timeIntervalSince(cached.at) < 120 { return cached.day }

        guard let info = await Self.lookupAircraft(registration: reg) else { throw LookupError.unknownTail }
        let trace = await Self.fetchTrace(hex: info.hex)
        guard !trace.isEmpty else { throw LookupError.noHistory }

        var legs = Self.legs(from: trace)
        if lookUpFlights {
            legs = await withLegFlights(legs)
        }

        let day = AircraftDay(
            registration: reg,
            hex: info.hex,
            typeName: info.type,
            owner: info.owner,
            legs: legs,
            lastSeen: trace.last?.time,
            lastPosition: trace.last?.coordinate
        )
        cache[reg] = (day, Date())
        return day
    }

    /// Looks up each leg's flight (route, times, delay). Newest legs first,
    /// at most 6, so a busy regional jet doesn't fire off a dozen requests.
    private func withLegFlights(_ legs: [AircraftLeg]) async -> [AircraftLeg] {
        var result = legs
        let wanted = legs.indices.reversed().prefix(6)

        for index in wanted {
            let leg = legs[index]
            if let query = leg.flightQuery {
                let date = leg.takeoff ?? Date()
                if let flight = try? await FlightStatsClient.flight(carrier: query.carrierCode, number: query.number, date: date) {
                    result[index].flight = flight
                    continue
                }
            }
            // Fallback: the community callsign → route database.
            if let callsign = leg.callsign {
                await FlightRouteService.shared.load(callsign: callsign)
                if let route = FlightRouteService.shared.route(for: callsign, departingFrom: leg.takeoffCoordinate) {
                    result[index].originCode = route.origin.code
                    result[index].destinationCode = route.destination.code
                }
            }
        }
        return result
    }

    // MARK: Tail → hex, type and owner

    private struct AircraftInfo {
        let hex: String
        let type: String?
        let owner: String?
    }

    /// The built-in database first, then adsbdb.com for anything it lacks.
    private static func lookupAircraft(registration: String) async -> AircraftInfo? {
        if let known = AircraftDatabase.shared.record(registration: registration) {
            return AircraftInfo(hex: known.hex, type: known.typeName, owner: known.operatorName)
        }
        guard registration.count >= 3,
              let encoded = registration.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.adsbdb.com/v0/aircraft/\(encoded)") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let fetched = try? await URLSession.shared.data(for: request),
              (fetched.1 as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: fetched.0) as? [String: Any],
              let body = root["response"] as? [String: Any],
              let aircraft = body["aircraft"] as? [String: Any],
              let hex = (aircraft["mode_s"] as? String)?.lowercased(),
              hex.count == 6 else {
            // Any US tail still has a radar ID, just no type or owner.
            return USRegistration.hex(for: registration).map { AircraftInfo(hex: $0, type: nil, owner: nil) }
        }

        let manufacturer = aircraft["manufacturer"] as? String
        let type = aircraft["type"] as? String
        let typeName = [manufacturer, type].compactMap { $0 }.joined(separator: " ")
        return AircraftInfo(
            hex: hex,
            type: typeName.isEmpty ? nil : typeName,
            owner: aircraft["registered_owner"] as? String
        )
    }

    // MARK: adsb.lol trace

    struct TracePoint {
        let time: Date
        let coordinate: CLLocationCoordinate2D
        let onGround: Bool
        let altitudeFeet: Double?
        let startsNewLeg: Bool
        let callsign: String?
    }

    nonisolated static func fetchTrace(hex: String) async -> [TracePoint] {
        let folder = String(hex.suffix(2))
        async let full = fetchTraceFile("https://globe.adsb.lol/data/traces/\(folder)/trace_full_\(hex).json")
        async let recent = fetchTraceFile("https://globe.adsb.lol/data/traces/\(folder)/trace_recent_\(hex).json")
        let all = await full + recent

        var seen = Set<Int>()
        return all
            .sorted { $0.time < $1.time }
            .filter { seen.insert(Int($0.time.timeIntervalSince1970)).inserted }
    }

    /// tar1090 trace rows: [secondsAfterBase, lat, lon, altitudeFt|"ground",
    /// groundSpeed, track, flags, verticalRate, details{flight…}, …].
    nonisolated private static func fetchTraceFile(_ urlString: String) async -> [TracePoint] {
        guard let url = URL(string: urlString) else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let fetched = try? await URLSession.shared.data(for: request),
              (fetched.1 as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: fetched.0) as? [String: Any],
              let base = (root["timestamp"] as? NSNumber)?.doubleValue,
              let rows = root["trace"] as? [[Any]] else { return [] }

        var points: [TracePoint] = []
        points.reserveCapacity(rows.count)
        for row in rows where row.count >= 7 {
            guard let offset = (row[0] as? NSNumber)?.doubleValue,
                  let lat = (row[1] as? NSNumber)?.doubleValue,
                  let lon = (row[2] as? NSNumber)?.doubleValue else { continue }
            let flags = (row[6] as? NSNumber)?.intValue ?? 0
            let details = row.count > 8 ? row[8] as? [String: Any] : nil
            let callsign = (details?["flight"] as? String)?.trimmingCharacters(in: .whitespaces)
            points.append(TracePoint(
                time: Date(timeIntervalSince1970: base + offset),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                onGround: (row[3] as? String) == "ground",
                altitudeFeet: (row[3] as? NSNumber)?.doubleValue,
                startsNewLeg: flags & 2 != 0,
                callsign: (callsign?.isEmpty == false) ? callsign : nil
            ))
        }
        return points
    }

    // MARK: Splitting the day into legs

    /// Cuts the trace where the receiver network marks a new leg, where the
    /// plane lands and later takes off again, or where it vanished for 40+
    /// minutes and reappeared somewhere else.
    nonisolated static func legs(from points: [TracePoint], now: Date = Date()) -> [AircraftLeg] {
        guard !points.isEmpty else { return [] }

        var segments: [[TracePoint]] = [[]]
        for (index, point) in points.enumerated() {
            if index > 0 {
                let previous = points[index - 1]
                let gap = point.time.timeIntervalSince(previous.time)
                let landedThenAirborne = previous.onGround && !point.onGround && segmentHasAirborne(segments[segments.count - 1])
                let longGap = gap > 40 * 60 && meters(previous.coordinate, point.coordinate) > 30_000
                if point.startsNewLeg || landedThenAirborne || longGap {
                    segments.append([])
                }
            }
            segments[segments.count - 1].append(point)
        }

        var legs: [AircraftLeg] = []
        for (index, segment) in segments.enumerated() {
            let airborne = segment.filter { !$0.onGround }
            // Ground-only segments are taxiing or parked, not a flight.
            guard airborne.count >= 3, let first = airborne.first, let last = segment.last else { continue }

            let isLastSegment = index == segments.count - 1
            let fresh = now.timeIntervalSince(last.time) < 10 * 60
            let stillFlying = isLastSegment && fresh && !last.onGround

            // Landing: the first ground point after the last airborne one, or
            // the last point seen low down (small airports often lack ground
            // coverage, so the plane just disappears on short final).
            var landing: Date?
            var landingCoordinate: CLLocationCoordinate2D?
            if !stillFlying {
                if let lastAir = segment.lastIndex(where: { !$0.onGround }),
                   lastAir + 1 < segment.count {
                    landing = segment[lastAir + 1].time
                    landingCoordinate = segment[lastAir + 1].coordinate
                } else if let lastAir = airborne.last, (lastAir.altitudeFeet ?? 0) < 6_000 || !fresh {
                    landing = lastAir.time
                    landingCoordinate = lastAir.coordinate
                }
            }

            // Most-seen callsign in the leg.
            let counts = segment.compactMap(\.callsign).reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            let callsign = counts.max { $0.value < $1.value }?.key

            legs.append(AircraftLeg(
                id: Int(first.time.timeIntervalSince1970),
                callsign: callsign,
                takeoff: first.time,
                landing: landing,
                takeoffCoordinate: first.coordinate,
                landingCoordinate: landingCoordinate ?? (stillFlying ? nil : last.coordinate),
                isAirborne: stillFlying
            ))
        }
        return legs
    }

    nonisolated private static func segmentHasAirborne(_ segment: [TracePoint]) -> Bool {
        segment.contains { !$0.onGround }
    }

    nonisolated private static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}

// MARK: - "Where's my plane" reading

/// What the inbound aircraft means for one flight.
struct InboundOutlook {
    enum State {
        /// The plane is already flying this flight.
        case onThisFlight
        /// The plane is flying (or flew) the leg before this one.
        case inbound(AircraftLeg)
        /// Seen earlier but no inbound leg yet (e.g. parked overnight here).
        case waiting
        /// This flight already landed.
        case finished
        /// Departure is too far off to say which flight brings the plane in.
        case tooEarly
    }

    let state: State
    /// Earlier legs today, oldest first (not counting this flight).
    let earlierLegs: [AircraftLeg]
    /// Minutes this flight may leave late because the plane arrives late.
    let likelyDelayMinutes: Int?
    /// When the inbound plane is expected at the gate.
    let inboundArrival: Date?

    /// Minimum time a regional jet needs on the ground between flights.
    static let minimumTurnMinutes = 35

    static func make(for flight: FlightStatsFlight, day: AircraftDay) -> InboundOutlook {
        let myNumber = flight.flightNumber
        let departure = flight.scheduledDeparture ?? flight.estimatedDeparture ?? Date()

        func isThisFlight(_ leg: AircraftLeg) -> Bool {
            if let query = leg.flightQuery, query.number == myNumber,
               query.carrierCode == flight.carrierCode { return true }
            if let legFlight = leg.flight, legFlight.id == flight.id { return true }
            return false
        }

        // Legs that started before this flight's departure (with slack for
        // early departures), excluding this flight itself.
        let earlier = day.legs.filter { leg in
            guard !isThisFlight(leg), let takeoff = leg.takeoff else { return false }
            return takeoff < departure.addingTimeInterval(-15 * 60)
        }

        if flight.isLanded {
            return InboundOutlook(state: .finished, earlierLegs: earlier, likelyDelayMinutes: nil, inboundArrival: nil)
        }

        if flight.hasDeparted || day.legs.last.map(isThisFlight) == true {
            return InboundOutlook(state: .onThisFlight, earlierLegs: earlier, likelyDelayMinutes: nil, inboundArrival: nil)
        }

        if departure.timeIntervalSinceNow > 10 * 3600 {
            return InboundOutlook(state: .tooEarly, earlierLegs: earlier, likelyDelayMinutes: nil, inboundArrival: nil)
        }

        guard let inbound = earlier.last else {
            return InboundOutlook(state: .waiting, earlierLegs: earlier, likelyDelayMinutes: nil, inboundArrival: nil)
        }

        // The inbound's expected arrival: FlightStats' estimate, else the
        // landing we saw plus a few minutes to taxi in.
        let arrival = inbound.flight?.estimatedArrival
            ?? inbound.flight?.scheduledArrival
            ?? inbound.landing?.addingTimeInterval(8 * 60)

        var delay: Int?
        if let arrival {
            let ready = arrival.addingTimeInterval(TimeInterval(minimumTurnMinutes * 60))
            let late = Int(ready.timeIntervalSince(departure) / 60)
            delay = late > 5 ? late : 0
        }

        return InboundOutlook(state: .inbound(inbound), earlierLegs: earlier, likelyDelayMinutes: delay, inboundArrival: arrival)
    }
}
