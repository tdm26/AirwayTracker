//
//  FlightHistoryService.swift
//  Airwaytracker
//
//  Loads where a plane has been on its current flight, including the part
//  before the app was opened, so the map can show the whole path and the
//  replay screen can play it back.
//
//  Free sources, no API key, tried in order:
//    1. adsb.lol's flight trace (the same data its own map draws when you
//       tap a plane): a point every few seconds with altitude and speed.
//    2. OpenSky Network's live track: fewer points and no speed, so speed is
//       worked out from the distance between points.
//  If both fail the replay screen says so, and the map keeps the trail the
//  app collected itself.
//

import CoreLocation
import Foundation

struct FlightHistoryPoint: Identifiable, Hashable {
    let time: Date
    let coordinate: CLLocationCoordinate2D
    /// nil when unknown; 0 while on the ground.
    let altitudeFeet: Double?
    let speedKnots: Double?
    let onGround: Bool

    var id: Date { time }

    static func == (lhs: FlightHistoryPoint, rhs: FlightHistoryPoint) -> Bool {
        lhs.time == rhs.time
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(time)
    }
}

struct FlightHistory {
    let icao24: String
    let points: [FlightHistoryPoint]
    /// Shown under the replay so people know where the data came from.
    let sourceName: String

    var startTime: Date { points.first?.time ?? Date() }
    var endTime: Date { points.last?.time ?? Date() }
    var duration: TimeInterval { endTime.timeIntervalSince(startTime) }
    var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }
    var altitudesMeters: [Double?] { points.map { $0.altitudeFeet.map { $0 * 0.3048 } } }

    /// The point at a given moment, sliding smoothly between recorded points.
    func point(at time: Date) -> FlightHistoryPoint? {
        guard let first = points.first, let last = points.last else { return nil }
        if time <= first.time { return first }
        if time >= last.time { return last }

        // Binary search for the first point after `time`.
        var low = 0
        var high = points.count - 1
        while low < high {
            let mid = (low + high) / 2
            if points[mid].time <= time { low = mid + 1 } else { high = mid }
        }
        let after = points[low]
        let before = points[max(0, low - 1)]
        let span = after.time.timeIntervalSince(before.time)
        let fraction = span > 0 ? time.timeIntervalSince(before.time) / span : 0

        func mix(_ a: Double?, _ b: Double?) -> Double? {
            guard let a, let b else { return a ?? b }
            return a + (b - a) * fraction
        }

        return FlightHistoryPoint(
            time: time,
            coordinate: CLLocationCoordinate2D(
                latitude: before.coordinate.latitude + (after.coordinate.latitude - before.coordinate.latitude) * fraction,
                longitude: before.coordinate.longitude + (after.coordinate.longitude - before.coordinate.longitude) * fraction
            ),
            altitudeFeet: mix(before.altitudeFeet, after.altitudeFeet),
            speedKnots: mix(before.speedKnots, after.speedKnots),
            onGround: fraction < 0.5 ? before.onGround : after.onGround
        )
    }

    /// Direction of travel at a moment, for pointing the replay plane.
    func heading(at time: Date) -> Double {
        guard let here = point(at: time) else { return 0 }
        let ahead = point(at: time.addingTimeInterval(20)) ?? here
        let behind = point(at: time.addingTimeInterval(-20)) ?? here
        return FlightHistoryService.bearing(from: behind.coordinate, to: ahead.coordinate)
    }
}

@MainActor
final class FlightHistoryService: ObservableObject {
    static let shared = FlightHistoryService()

    enum LoadState: Equatable {
        case idle, loading, loaded, unavailable
    }

    @Published private(set) var histories: [String: FlightHistory] = [:]
    @Published private(set) var states: [String: LoadState] = [:]

    private var loadedAt: [String: Date] = [:]
    /// A flight keeps moving, so a history older than this is fetched again.
    private let refreshInterval: TimeInterval = 2 * 60
    private let maxPoints = 900

    func history(for icao24: String?) -> FlightHistory? {
        guard let icao24 else { return nil }
        return histories[icao24.lowercased()]
    }

    func state(for icao24: String?) -> LoadState {
        guard let icao24 else { return .idle }
        return states[icao24.lowercased()] ?? .idle
    }

    func load(icao24: String?, force: Bool = false) async {
        guard let key = icao24?.lowercased().trimmingCharacters(in: .whitespaces),
              key.count == 6, key.allSatisfy(\.isHexDigit) else { return }
        if states[key] == .loading { return }
        if !force, let loadedAt = loadedAt[key], Date().timeIntervalSince(loadedAt) < refreshInterval { return }

        states[key] = .loading

        var result: FlightHistory?
        if let points = try? await fetchADSBLolTrace(icao24: key), points.count > 1 {
            result = FlightHistory(icao24: key, points: points, sourceName: "adsb.lol")
        } else if let points = try? await fetchOpenSkyTrack(icao24: key), points.count > 1 {
            result = FlightHistory(icao24: key, points: points, sourceName: "OpenSky Network")
        }

        loadedAt[key] = Date()
        if let result {
            histories[key] = FlightHistory(
                icao24: key,
                points: Self.thinned(Self.currentFlight(result.points), to: maxPoints),
                sourceName: result.sourceName
            )
            states[key] = .loaded
            print("[History] \(key) \(histories[key]?.points.count ?? 0) points from \(result.sourceName)")
        } else {
            // Keep an older history if we had one; only report "unavailable" when we never got any.
            states[key] = histories[key] == nil ? .unavailable : .loaded
            print("[History] \(key) no history available")
        }
    }

    // MARK: - adsb.lol

    /// tar1090 trace format: {"timestamp": base, "trace": [[secondsAfterBase,
    /// lat, lon, altitudeFt or "ground", groundSpeedKt, track, flags, ...]]}.
    /// Flag bit 2 marks the start of a new flight leg.
    nonisolated private func fetchADSBLolTrace(icao24: String) async throws -> [FlightHistoryPoint] {
        let folder = String(icao24.suffix(2))
        guard let url = URL(string: "https://globe.adsb.lol/data/traces/\(folder)/trace_full_\(icao24).json") else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = (root["timestamp"] as? NSNumber)?.doubleValue,
              let rows = root["trace"] as? [[Any]] else { return [] }

        var points: [FlightHistoryPoint] = []
        points.reserveCapacity(rows.count)
        for row in rows where row.count >= 7 {
            guard let offset = (row[0] as? NSNumber)?.doubleValue,
                  let lat = (row[1] as? NSNumber)?.doubleValue,
                  let lon = (row[2] as? NSNumber)?.doubleValue else { continue }

            let onGround = (row[3] as? String) == "ground"
            let altitude = onGround ? 0 : (row[3] as? NSNumber)?.doubleValue
            let speed = (row[4] as? NSNumber)?.doubleValue
            let flags = (row[6] as? NSNumber)?.intValue ?? 0

            // New leg: drop everything from the previous flight.
            if flags & 2 != 0 { points.removeAll(keepingCapacity: true) }

            points.append(FlightHistoryPoint(
                time: Date(timeIntervalSince1970: base + offset),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                altitudeFeet: altitude,
                speedKnots: speed,
                onGround: onGround
            ))
        }
        return points
    }

    // MARK: - OpenSky

    /// path rows: [time, lat, lon, baroAltitudeMeters, trueTrack, onGround].
    nonisolated private func fetchOpenSkyTrack(icao24: String) async throws -> [FlightHistoryPoint] {
        guard let url = URL(string: "https://opensky-network.org/api/tracks/all?icao24=\(icao24)&time=0") else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let path = root["path"] as? [[Any]] else { return [] }

        var points: [FlightHistoryPoint] = []
        for row in path where row.count >= 6 {
            guard let time = (row[0] as? NSNumber)?.doubleValue,
                  let lat = (row[1] as? NSNumber)?.doubleValue,
                  let lon = (row[2] as? NSNumber)?.doubleValue else { continue }
            let onGround = (row[5] as? Bool) ?? false
            let meters = (row[3] as? NSNumber)?.doubleValue
            points.append(FlightHistoryPoint(
                time: Date(timeIntervalSince1970: time),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                altitudeFeet: onGround ? 0 : meters.map { $0 / 0.3048 },
                speedKnots: nil,
                onGround: onGround
            ))
        }
        return Self.withComputedSpeeds(points.sorted { $0.time < $1.time })
    }

    // MARK: - Helpers

    /// Only the latest flight: cut at any gap over 45 minutes, or where the
    /// plane sat on the ground for a long stop.
    nonisolated static func currentFlight(_ points: [FlightHistoryPoint]) -> [FlightHistoryPoint] {
        guard points.count > 1 else { return points }
        var start = 0
        for index in 1..<points.count {
            let gap = points[index].time.timeIntervalSince(points[index - 1].time)
            if gap > 45 * 60 { start = index }
        }
        return Array(points[start...])
    }

    /// Keeps at most `limit` points, spread evenly, always keeping the last.
    nonisolated static func thinned(_ points: [FlightHistoryPoint], to limit: Int) -> [FlightHistoryPoint] {
        guard points.count > limit, limit > 1 else { return points }
        let step = Double(points.count - 1) / Double(limit - 1)
        return (0..<limit).map { points[Int((Double($0) * step).rounded())] }
    }

    /// Fills in ground speed from distance ÷ time where a source has none.
    nonisolated static func withComputedSpeeds(_ points: [FlightHistoryPoint]) -> [FlightHistoryPoint] {
        guard points.count > 1 else { return points }
        return points.indices.map { index in
            let point = points[index]
            if point.speedKnots != nil { return point }
            let a = points[max(0, index - 1)]
            let b = points[min(points.count - 1, index + 1)]
            let seconds = b.time.timeIntervalSince(a.time)
            var knots: Double?
            if seconds > 0 {
                let meters = CLLocation(latitude: a.coordinate.latitude, longitude: a.coordinate.longitude)
                    .distance(from: CLLocation(latitude: b.coordinate.latitude, longitude: b.coordinate.longitude))
                let value = meters / seconds * 1.943_844
                knots = value < 800 ? value : nil
            }
            return FlightHistoryPoint(
                time: point.time,
                coordinate: point.coordinate,
                altitudeFeet: point.altitudeFeet,
                speedKnots: knots,
                onGround: point.onGround
            )
        }
    }

    nonisolated static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let deltaLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(deltaLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLon)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }
}
