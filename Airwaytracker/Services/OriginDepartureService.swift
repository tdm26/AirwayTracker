//
//  OriginDepartureService.swift
//  Airwaytracker
//
//  Follows an inbound flight from its origin: which gate it left from, when
//  it pushed back and started taxiing, when it took off and (later) when it
//  landed at BGR. Two free sources, no API key:
//
//    1. FlightStats' public flight page (already used for BGR lookups) for
//       the origin airport, origin gate, scheduled departure and its best
//       departure time (usually the pushback time once the flight has left).
//    2. adsb.lol's flight trace for the plane (the same data its own map
//       draws) for the moments the plane actually started rolling, lifted
//       off and touched down. A plane is only seen on the ground where
//       volunteers have a receiver nearby, so taxi start can be missing at
//       some airports; takeoff is almost always there.
//
//  The plane's ICAO hex comes from the live radar match when the plane is
//  near BGR, otherwise from its tail number: the built-in aircraft
//  database first, then adsbdb.com.
//

import CoreLocation
import Foundation

// MARK: - FlightStats departure data

struct FlightStatsDepartureInfo: Equatable {
    let airportCode: String?
    let airportCity: String?
    let gate: String?
    let terminal: String?
    let scheduledDeparture: Date?
    /// FlightStats' best departure time: estimated, or actual once it left.
    let bestDeparture: Date?
    let isActual: Bool
    /// True when `bestDeparture` is a takeoff (runway) time, false for pushback (gate).
    let isRunwayTime: Bool
}

// MARK: - What the trace shows

struct OriginTraceMilestones: Equatable {
    /// First time the plane rolled after sitting at the gate (pushback / taxi out).
    var taxiStart: Date?
    var takeoff: Date?
    var landing: Date?
    /// Where the plane is right now, when the trace is fresh.
    var current: CurrentState?
    var fetchedAt: Date

    enum CurrentState: Equatable {
        case parked
        case taxiing
        case airborne
    }
}

/// One step of the origin-to-BGR timeline shown on the flight card.
struct OriginTimelineStep: Identifiable, Equatable {
    enum Status { case done, now, upcoming }

    let id: String
    let title: String
    let detail: String?
    let time: Date?
    /// "~" in front of the time when it's an estimate or schedule.
    let isEstimate: Bool
    let status: Status
}

struct OriginDepartureSnapshot: Equatable {
    let originCode: String?
    let originCity: String?
    let originGate: String?
    let originTerminal: String?
    let steps: [OriginTimelineStep]
    /// Taxi-out length, once both pushback and takeoff are known.
    let taxiMinutes: Int?
    /// Plain-words note on where the times came from.
    let sourceNote: String
}

// MARK: - Service

@MainActor
final class OriginDepartureService: ObservableObject {
    static let shared = OriginDepartureService()

    /// Keyed by the flight card's track id.
    @Published private(set) var milestones: [String: OriginTraceMilestones] = [:]

    private var hexByRegistration: [String: String] = [:]
    private var registrationMisses: [String: Date] = [:]
    private var inFlight: Set<String> = []
    private let refreshInterval: TimeInterval = 60

    /// Refreshes the trace milestones for a flight. Cheap to call often: it
    /// only goes to the network once a minute per flight.
    func refresh(
        key: String,
        icao24Hint: String?,
        registration: String?,
        origin: CLLocationCoordinate2D?,
        scheduledDeparture: Date?
    ) async {
        if let existing = milestones[key], Date().timeIntervalSince(existing.fetchedAt) < refreshInterval { return }
        guard !inFlight.contains(key) else { return }
        inFlight.insert(key)
        defer { inFlight.remove(key) }

        let hint = icao24Hint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hex: String?
        if let hint, !hint.isEmpty {
            hex = hint
        } else {
            hex = await lookupHex(registration: registration)
        }
        guard let hex else { return }

        let points = await Self.fetchTrace(icao24: hex)
        guard !points.isEmpty else { return }

        var result = Self.milestones(in: points, origin: origin, scheduledDeparture: scheduledDeparture)
        result.fetchedAt = Date()
        milestones[key] = result
        print("[OriginTrace] \(key) hex=\(hex) taxi=\(String(describing: result.taxiStart)) takeoff=\(String(describing: result.takeoff)) landing=\(String(describing: result.landing))")
    }

    // MARK: Tail → ICAO hex

    private func lookupHex(registration: String?) async -> String? {
        guard let reg = registration?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              reg.count >= 3 else { return nil }
        if let known = AircraftDatabase.shared.hex(registration: reg) { return known }
        if let cached = hexByRegistration[reg] { return cached }
        if let missedAt = registrationMisses[reg], Date().timeIntervalSince(missedAt) < 30 * 60 { return nil }

        guard let encoded = reg.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.adsbdb.com/v0/aircraft/\(encoded)") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let body = root["response"] as? [String: Any],
                  let aircraft = body["aircraft"] as? [String: Any],
                  let modeS = (aircraft["mode_s"] as? String)?.lowercased(),
                  modeS.count == 6 else {
                registrationMisses[reg] = Date()
                return nil
            }
            hexByRegistration[reg] = modeS
            return modeS
        } catch {
            registrationMisses[reg] = Date()
            return nil
        }
    }

    // MARK: adsb.lol trace

    struct TracePoint {
        let time: Date
        let coordinate: CLLocationCoordinate2D
        let onGround: Bool
        let speedKnots: Double?
        /// The receiver network marks the first point of a new flight leg.
        let startsNewLeg: Bool
    }

    /// tar1090 trace format: {"timestamp": base, "trace": [[secondsAfterBase,
    /// lat, lon, altitudeFt or "ground", groundSpeedKt, track, flags, ...]]}.
    /// `trace_full` is the whole day, `trace_recent` the last few minutes;
    /// both are merged so the newest positions are included.
    nonisolated static func fetchTrace(icao24: String) async -> [TracePoint] {
        let folder = String(icao24.suffix(2))
        async let full = fetchTraceFile("https://globe.adsb.lol/data/traces/\(folder)/trace_full_\(icao24).json")
        async let recent = fetchTraceFile("https://globe.adsb.lol/data/traces/\(folder)/trace_recent_\(icao24).json")
        let all = await full + recent

        var seen: Set<Int> = []
        return all
            .sorted { $0.time < $1.time }
            .filter { seen.insert(Int($0.time.timeIntervalSince1970)).inserted }
    }

    nonisolated private static func fetchTraceFile(_ urlString: String) async -> [TracePoint] {
        guard let url = URL(string: urlString) else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let fetched = await fetchData(request),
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
            points.append(TracePoint(
                time: Date(timeIntervalSince1970: base + offset),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                onGround: (row[3] as? String) == "ground",
                speedKnots: (row[4] as? NSNumber)?.doubleValue,
                startsNewLeg: flags & 2 != 0
            ))
        }
        return points
    }

    nonisolated private static func fetchData(_ request: URLRequest) async -> (Data, URLResponse)? {
        try? await URLSession.shared.data(for: request)
    }

    // MARK: Reading the trace

    /// Splits the day's trace into flights (ground → air → ground) and picks
    /// the one that took off nearest the origin and the scheduled time.
    nonisolated static func milestones(
        in points: [TracePoint],
        origin: CLLocationCoordinate2D?,
        scheduledDeparture: Date?
    ) -> OriginTraceMilestones {
        struct Leg { var takeoffIndex: Int; var landingIndex: Int? }

        var legs: [Leg] = []
        for index in points.indices.dropFirst() where points[index - 1].onGround && !points[index].onGround {
            legs.append(Leg(takeoffIndex: index, landingIndex: nil))
        }
        for legIndex in legs.indices {
            let start = legs[legIndex].takeoffIndex
            let end = legIndex + 1 < legs.count ? legs[legIndex + 1].takeoffIndex : points.count
            legs[legIndex].landingIndex = (start..<end).dropFirst().first { points[$0].onGround && !points[$0 - 1].onGround }
        }

        func score(_ leg: Leg) -> Double {
            let takeoff = points[leg.takeoffIndex]
            var value = 0.0
            if let origin {
                value += meters(takeoff.coordinate, origin) / 1_000 // km off the origin
            }
            if let scheduledDeparture {
                value += abs(takeoff.time.timeIntervalSince(scheduledDeparture)) / 60 // minutes off schedule
            } else {
                value -= takeoff.time.timeIntervalSince1970 / 60 // latest wins
            }
            return value
        }

        let plausible = legs.filter { leg in
            let takeoff = points[leg.takeoffIndex]
            if let origin, meters(takeoff.coordinate, origin) > 25_000 { return false }
            if let scheduledDeparture {
                let offset = takeoff.time.timeIntervalSince(scheduledDeparture)
                if offset < -2 * 3600 || offset > 14 * 3600 { return false }
            }
            return true
        }

        let now = Date()
        let last = points.last
        let isFresh = last.map { now.timeIntervalSince($0.time) < 5 * 60 } ?? false

        guard let leg = plausible.min(by: { score($0) < score($1) }) else {
            // Not off the ground yet: is it sitting or rolling at the origin?
            var result = OriginTraceMilestones(fetchedAt: now)
            if let last, isFresh, last.onGround,
               origin.map({ meters(last.coordinate, $0) < 8_000 }) ?? true {
                let rolling = (last.speedKnots ?? 0) >= 3
                result.current = rolling ? .taxiing : .parked
                if rolling { result.taxiStart = taxiStart(in: points, before: points.count) }
            }
            return result
        }

        var result = OriginTraceMilestones(fetchedAt: now)
        result.takeoff = points[leg.takeoffIndex].time
        result.taxiStart = taxiStart(in: points, before: leg.takeoffIndex)
        if let landingIndex = leg.landingIndex {
            result.landing = points[landingIndex].time
        } else if isFresh {
            result.current = .airborne
        }
        return result
    }

    /// Walks back from takeoff through the ground roll to the last time the
    /// plane sat still for 8+ minutes (the gate); taxi start is the first
    /// movement after that. Holds short of the runway are shorter than that,
    /// so they don't count.
    nonisolated private static func taxiStart(in points: [TracePoint], before endIndex: Int) -> Date? {
        var index = endIndex - 1
        var earliestMoving: Date?
        while index >= 0, points[index].onGround {
            let point = points[index]
            if (point.speedKnots ?? 0) >= 3 {
                earliestMoving = point.time
            } else if let earliestMoving, earliestMoving.timeIntervalSince(point.time) >= 8 * 60 {
                return earliestMoving
            }
            if point.startsNewLeg { break }
            index -= 1
        }
        // Receiver lost the plane at the gate: the first roll we saw is the best we have.
        return earliestMoving
    }

    nonisolated private static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}
