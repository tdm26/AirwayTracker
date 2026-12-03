//
//  MapairplaneViewtrack.swift
//  Airwaytrack
//
//  Created by CodeU on 12/16/25.
//

import Foundation
import MapKit
import CoreLocation
import SwiftUI

enum HeadingSource: String {
    case trackerHeading
    case movementBearing
    case targetBearing
    case previousHeading
    case unavailable
}

enum HeadingConfidence: String {
    case high
    case medium
    case low
    case unavailable
}

struct HeadingResult {
    let headingDegrees: Double?
    let source: HeadingSource
    let confidence: HeadingConfidence
    let movementBearingDegrees: Double?
}

struct Aircraft: Identifiable, Equatable {
    var id: String { icao24 }

    var icao24: String
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var typeDescription: String?
    var operatorName: String?
    var coordinate: CLLocationCoordinate2D
    var realCoordinate: CLLocationCoordinate2D?
    var altitude: Double?
    var heading: Double?
    var trueHeading: Double?
    var navHeading: Double?
    var speedKnots: Double?
    var verticalRateFPM: Double?
    var distanceNauticalMiles: Double?
    var category: String?
    var emergency: String?
    var source: String
    var lastSeen: Date
    var lastPosition: CLLocationCoordinate2D?
    var lastPositionAge: TimeInterval?
    var headingChangeDegreesPerSecond: Double?
    var displayHeadingDegrees: Double?
    var headingSource: HeadingSource = .unavailable
    var headingConfidence: HeadingConfidence = .unavailable
    var movementBearingDegrees: Double?

    var trackerHeadingDegrees: Double? {
        AircraftHeadingResolver.validHeading(trueHeading)
        ?? AircraftHeadingResolver.validHeading(heading)
        ?? AircraftHeadingResolver.validHeading(navHeading)
    }

    var displayHeading: Double? {
        displayHeadingDegrees ?? trackerHeadingDegrees
    }

    static func == (lhs: Aircraft, rhs: Aircraft) -> Bool {
        lhs.icao24 == rhs.icao24
    }
}

enum AircraftHeadingResolver {
    static func resolve(
        aircraft: Aircraft,
        previousTrackPoint: CLLocationCoordinate2D?,
        currentTrackPoint: CLLocationCoordinate2D?,
        targetCoordinate: CLLocationCoordinate2D?,
        previousHeading: Double?
    ) -> HeadingResult {
        let trackerHeading = aircraft.trackerHeadingDegrees
        let speedKnots = aircraft.speedKnots
        let minimumMovementDistance = (speedKnots ?? 0) <= 40 ? 8.0 : 20.0
        let movementBearing = movementBearing(
            previousTrackPoint: previousTrackPoint,
            currentTrackPoint: currentTrackPoint,
            minimumDistanceMeters: minimumMovementDistance
        )
        let previousDisplayHeading = validHeading(previousHeading)

        if let speedKnots, speedKnots < 3 {
            if let previousDisplayHeading {
                return HeadingResult(
                    headingDegrees: previousDisplayHeading,
                    source: .previousHeading,
                    confidence: .low,
                    movementBearingDegrees: movementBearing
                )
            }

            if let trackerHeading {
                return HeadingResult(
                    headingDegrees: trackerHeading,
                    source: .trackerHeading,
                    confidence: .low,
                    movementBearingDegrees: movementBearing
                )
            }
        }

        if let speedKnots,
           speedKnots >= 3,
           speedKnots <= 35,
           let movementBearing {
            return HeadingResult(
                headingDegrees: movementBearing,
                source: .movementBearing,
                confidence: .medium,
                movementBearingDegrees: movementBearing
            )
        }

        if let trackerHeading {
            return HeadingResult(
                headingDegrees: trackerHeading,
                source: .trackerHeading,
                confidence: .high,
                movementBearingDegrees: movementBearing
            )
        }

        if let movementBearing {
            return HeadingResult(
                headingDegrees: movementBearing,
                source: .movementBearing,
                confidence: .medium,
                movementBearingDegrees: movementBearing
            )
        }

        if let currentTrackPoint,
           let targetCoordinate,
           shouldUseTargetBearingFallback(
            previousTrackPoint: previousTrackPoint,
            currentTrackPoint: currentTrackPoint,
            targetCoordinate: targetCoordinate
           ) {
            return HeadingResult(
                headingDegrees: bearingDegrees(from: currentTrackPoint, to: targetCoordinate),
                source: .targetBearing,
                confidence: .low,
                movementBearingDegrees: nil
            )
        }

        if let previousDisplayHeading {
            return HeadingResult(
                headingDegrees: previousDisplayHeading,
                source: .previousHeading,
                confidence: .low,
                movementBearingDegrees: nil
            )
        }

        return HeadingResult(
            headingDegrees: nil,
            source: .unavailable,
            confidence: .unavailable,
            movementBearingDegrees: nil
        )
    }

    static func aircraftWithResolvedHeading(
        _ aircraft: Aircraft,
        previousAircraft: Aircraft?,
        targetCoordinate: CLLocationCoordinate2D?
    ) -> Aircraft {
        let currentCoordinate = aircraft.realCoordinate ?? aircraft.coordinate
        let previousCoordinate =
            aircraft.lastPosition ??
            previousAircraft?.realCoordinate ??
            previousAircraft?.coordinate
        let previousResolvedHeading =
            previousAircraft?.displayHeadingDegrees ??
            aircraft.displayHeadingDegrees
        let previousHeading =
            previousResolvedHeading ??
            previousAircraft?.displayHeading

        let result = resolve(
            aircraft: aircraft,
            previousTrackPoint: previousCoordinate,
            currentTrackPoint: currentCoordinate,
            targetCoordinate: targetCoordinate,
            previousHeading: previousHeading
        )

        var resolved = aircraft
        resolved.headingSource = result.source
        resolved.headingConfidence = result.confidence
        resolved.movementBearingDegrees = result.movementBearingDegrees

        if let heading = result.headingDegrees {
            resolved.displayHeadingDegrees = smoothHeading(
                oldHeading: previousResolvedHeading,
                newHeading: heading,
                maxChangeDegrees: result.source == .movementBearing ? 45 : 12
            )
        } else {
            resolved.displayHeadingDegrees = previousHeading
        }

        return resolved
    }

    static func validHeading(_ heading: Double?) -> Double? {
        guard let heading, heading.isFinite else { return nil }
        guard heading >= 0, heading <= 360 else { return nil }
        return normalizeDegrees(heading)
    }

    static func normalizeDegrees(_ degrees: Double) -> Double {
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value < 0 {
            value += 360
        }
        return value
    }

    static func shortestAngleDelta(from old: Double, to new: Double) -> Double {
        let delta = normalizeDegrees(new - old)
        return delta > 180 ? delta - 360 : delta
    }

    static func smoothHeading(
        oldHeading: Double?,
        newHeading: Double,
        maxChangeDegrees: Double = 12
    ) -> Double {
        guard let oldHeading else {
            return normalizeDegrees(newHeading)
        }

        let delta = shortestAngleDelta(from: oldHeading, to: newHeading)
        let clampedDelta = max(-maxChangeDegrees, min(maxChangeDegrees, delta))
        return normalizeDegrees(oldHeading + clampedDelta)
    }

    static func bearingDegrees(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) -> Double {
        let lat1 = start.latitude * .pi / 180
        let lon1 = start.longitude * .pi / 180
        let lat2 = end.latitude * .pi / 180
        let lon2 = end.longitude * .pi / 180
        let dLon = lon2 - lon1
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalizeDegrees(atan2(y, x) * 180 / .pi)
    }

    static func distanceMeters(
        from lhs: CLLocationCoordinate2D,
        to rhs: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }

    private static func movementBearing(
        previousTrackPoint: CLLocationCoordinate2D?,
        currentTrackPoint: CLLocationCoordinate2D?,
        minimumDistanceMeters: CLLocationDistance
    ) -> Double? {
        guard let previousTrackPoint,
              let currentTrackPoint else {
            return nil
        }

        let movedMeters = distanceMeters(from: previousTrackPoint, to: currentTrackPoint)
        guard movedMeters > minimumDistanceMeters else { return nil }

        return bearingDegrees(from: previousTrackPoint, to: currentTrackPoint)
    }

    private static func shouldUseTargetBearingFallback(
        previousTrackPoint: CLLocationCoordinate2D?,
        currentTrackPoint: CLLocationCoordinate2D,
        targetCoordinate: CLLocationCoordinate2D
    ) -> Bool {
        guard let previousTrackPoint else { return false }

        let previousDistance = distanceMeters(from: previousTrackPoint, to: targetCoordinate)
        let currentDistance = distanceMeters(from: currentTrackPoint, to: targetCoordinate)
        let closingMeters = previousDistance - currentDistance

        return closingMeters > 80
    }
}

extension CLLocationCoordinate2D {
    static let bgr = CLLocationCoordinate2D(latitude: 44.8074444,
                                            longitude: -68.8281389)
}

func normalizedCallsign(_ value: String?) -> String? {
    value?
        .uppercased()
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: " ", with: "")
}

private func feetToMeters(_ feet: Double) -> Double {
    feet * 0.3048
}

private func metersPerSecondToKnots(_ metersPerSecond: Double) -> Double {
    metersPerSecond * 1.94384
}

private func normalizedRegistration(_ raw: String?) -> String? {
    raw?
        .uppercased()
        .replacingOccurrences(of: "-", with: "")
        .replacingOccurrences(of: " ", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func distanceMeters(from lhs: CLLocationCoordinate2D,
                            to rhs: CLLocationCoordinate2D) -> CLLocationDistance {
    CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
        .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
}

private func boundingBox(center: CLLocationCoordinate2D,
                         radiusNM: Double)
-> (lamin: Double, lomin: Double, lamax: Double, lomax: Double) {
    let dLat = radiusNM / 60.0
    let latRad = center.latitude * .pi / 180
    let dLon = radiusNM / (60.0 * max(0.2, cos(latRad)))

    return (
        lamin: center.latitude - dLat,
        lomin: center.longitude - dLon,
        lamax: center.latitude + dLat,
        lomax: center.longitude + dLon
    )
}

enum AircraftProviderKind: String {
    case airplanesLive = "Airplanes.live"
    case adsbLol = "adsb.lol"
    case openSky = "OpenSky"
}

protocol AircraftProvider {
    var kind: AircraftProviderKind { get }
    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft]
}

private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 8
    configuration.timeoutIntervalForResource = 8
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    return URLSession(configuration: configuration)
}()

private func checkHTTP(_ response: URLResponse) throws {
    guard let http = response as? HTTPURLResponse else { return }
    guard (200..<300).contains(http.statusCode) else {
        throw URLError(.badServerResponse)
    }
}

private struct ADSBXResponse: Decodable {
    let aircraft: [ADSBXAircraft]

    enum CodingKeys: String, CodingKey { case aircraft, ac }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.aircraft =
            (try? container.decode([ADSBXAircraft].self, forKey: .aircraft)) ??
            (try? container.decode([ADSBXAircraft].self, forKey: .ac)) ??
            []
    }
}

private struct ADSBXLastPosition: Decodable {
    let lat: Double?
    let lon: Double?
    let seenPos: Double?

    enum CodingKeys: String, CodingKey {
        case lat
        case lon
        case seenPos = "seen_pos"
    }
}

private struct ADSBXAircraft: Decodable {
    let hex: String?
    let flight: String?
    let r: String?
    let t: String?
    let desc: String?
    let ownOp: String?
    let lat: Double?
    let lon: Double?
    let rr_lat: Double?
    let rr_lon: Double?
    let alt_baro: Double?
    let alt_geom: Double?
    let track: Double?
    let true_heading: Double?
    let nav_heading: Double?
    let calc_track: Double?
    let gs: Double?
    let baro_rate: Double?
    let geom_rate: Double?
    let category: String?
    let emergency: String?
    let seen_pos: Double?
    let dst: Double?
    let lastPosition: ADSBXLastPosition?

    enum CodingKeys: String, CodingKey {
        case hex
        case flight
        case r
        case t
        case desc
        case ownOp
        case lat
        case lon
        case rr_lat
        case rr_lon
        case alt_baro
        case alt_geom
        case track
        case true_heading
        case nav_heading
        case calc_track
        case gs
        case baro_rate
        case geom_rate
        case category
        case emergency
        case seen_pos
        case dst
        case lastPosition
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hex = try container.decodeIfPresent(String.self, forKey: .hex)
        flight = try container.decodeIfPresent(String.self, forKey: .flight)
        r = try container.decodeIfPresent(String.self, forKey: .r)
        t = try container.decodeIfPresent(String.self, forKey: .t)
        desc = try container.decodeIfPresent(String.self, forKey: .desc)
        ownOp = try container.decodeIfPresent(String.self, forKey: .ownOp)
        lat = container.decodeFlexibleDouble(forKey: .lat)
        lon = container.decodeFlexibleDouble(forKey: .lon)
        rr_lat = container.decodeFlexibleDouble(forKey: .rr_lat)
        rr_lon = container.decodeFlexibleDouble(forKey: .rr_lon)
        alt_baro = container.decodeFlexibleDouble(forKey: .alt_baro)
        alt_geom = container.decodeFlexibleDouble(forKey: .alt_geom)
        track = container.decodeFlexibleDouble(forKey: .track)
        true_heading = container.decodeFlexibleDouble(forKey: .true_heading)
        nav_heading = container.decodeFlexibleDouble(forKey: .nav_heading)
        calc_track = container.decodeFlexibleDouble(forKey: .calc_track)
        gs = container.decodeFlexibleDouble(forKey: .gs)
        baro_rate = container.decodeFlexibleDouble(forKey: .baro_rate)
        geom_rate = container.decodeFlexibleDouble(forKey: .geom_rate)
        category = try container.decodeIfPresent(String.self, forKey: .category)
        emergency = try container.decodeIfPresent(String.self, forKey: .emergency)
        seen_pos = container.decodeFlexibleDouble(forKey: .seen_pos)
        dst = container.decodeFlexibleDouble(forKey: .dst)
        lastPosition = try container.decodeIfPresent(ADSBXLastPosition.self, forKey: .lastPosition)
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexibleDouble(forKey key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: key) {
            return Double(value)
        }
        if let raw = try? decodeIfPresent(String.self, forKey: key) {
            return Double(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }
}

private func makeAircraft(from sourceAircraft: ADSBXAircraft,
                          provider: AircraftProviderKind,
                          seenAt: Date) -> Aircraft? {
    guard
        let hex = sourceAircraft.hex?.lowercased(),
        let lat = sourceAircraft.lat ?? sourceAircraft.rr_lat,
        let lon = sourceAircraft.lon ?? sourceAircraft.rr_lon
    else {
        return nil
    }

    let lastCoordinate: CLLocationCoordinate2D? = {
        guard let last = sourceAircraft.lastPosition,
              let lat = last.lat,
              let lon = last.lon else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }()

    let altitudeFeet = sourceAircraft.alt_geom ?? sourceAircraft.alt_baro

    let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)

    return Aircraft(
        icao24: hex,
        callsign: normalizedCallsign(sourceAircraft.flight),
        registration: normalizedRegistration(sourceAircraft.r),
        typeCode: sourceAircraft.t?.uppercased(),
        typeDescription: sourceAircraft.desc?.trimmingCharacters(in: .whitespacesAndNewlines),
        operatorName: sourceAircraft.ownOp?.trimmingCharacters(in: .whitespacesAndNewlines),
        coordinate: coordinate,
        realCoordinate: coordinate,
        altitude: altitudeFeet.map(feetToMeters),
        heading: sourceAircraft.track ?? sourceAircraft.calc_track,
        trueHeading: sourceAircraft.true_heading,
        navHeading: sourceAircraft.nav_heading,
        speedKnots: sourceAircraft.gs,
        verticalRateFPM: sourceAircraft.geom_rate ?? sourceAircraft.baro_rate,
        distanceNauticalMiles: sourceAircraft.dst,
        category: sourceAircraft.category,
        emergency: sourceAircraft.emergency,
        source: provider.rawValue,
        lastSeen: seenAt,
        lastPosition: lastCoordinate,
        lastPositionAge: sourceAircraft.lastPosition?.seenPos ?? sourceAircraft.seen_pos,
        headingChangeDegreesPerSecond: nil
    )
}

struct AirplanesLiveProvider: AircraftProvider {
    let kind: AircraftProviderKind = .airplanesLive

    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft] {
        let radius = min(250, max(50, Int(radiusNM.rounded())))
        let url = URL(string: "https://api.airplanes.live/v2/point/\(center.latitude)/\(center.longitude)/\(radius)")!

        let (data, response) = try await session.data(from: url)
        try checkHTTP(response)

        let decoded = try JSONDecoder().decode(ADSBXResponse.self, from: data)
        let seenAt = Date()
        return decoded.aircraft.compactMap { makeAircraft(from: $0, provider: kind, seenAt: seenAt) }
    }
}

struct ADSBLolProvider: AircraftProvider {
    let kind: AircraftProviderKind = .adsbLol

    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft] {
        let radius = min(250, max(40, Int(radiusNM.rounded())))
        let url = URL(string: "https://api.adsb.lol/v2/point/\(center.latitude)/\(center.longitude)/\(radius)")!

        let (data, response) = try await session.data(from: url)
        try checkHTTP(response)

        let decoded = try JSONDecoder().decode(ADSBXResponse.self, from: data)
        let seenAt = Date()
        return decoded.aircraft.compactMap { makeAircraft(from: $0, provider: kind, seenAt: seenAt) }
    }
}

struct OpenSkyProvider: AircraftProvider {
    let kind: AircraftProviderKind = .openSky

    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft] {
        let box = boundingBox(center: center, radiusNM: radiusNM)

        var components = URLComponents(string: "https://opensky-network.org/api/states/all")!
        components.queryItems = [
            .init(name: "lamin", value: "\(box.lamin)"),
            .init(name: "lomin", value: "\(box.lomin)"),
            .init(name: "lamax", value: "\(box.lamax)"),
            .init(name: "lomax", value: "\(box.lomax)")
        ]

        let (data, response) = try await session.data(from: components.url!)
        try checkHTTP(response)

        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let states = json["states"] as? [[Any?]]
        else {
            return []
        }

        let seenAt = Date()

        return states.compactMap { state in
            guard
                let icao = state[0] as? String,
                let lon = state[5] as? Double,
                let lat = state[6] as? Double
            else {
                return nil
            }

            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)

            return Aircraft(
                icao24: icao.lowercased(),
                callsign: normalizedCallsign(state[1] as? String),
                registration: nil,
                typeCode: nil,
                typeDescription: nil,
                operatorName: nil,
                coordinate: coordinate,
                realCoordinate: coordinate,
                altitude: state[7] as? Double,
                heading: state[10] as? Double,
                trueHeading: nil,
                navHeading: nil,
                speedKnots: (state[9] as? Double).map(metersPerSecondToKnots),
                verticalRateFPM: nil,
                distanceNauticalMiles: nil,
                category: nil,
                emergency: nil,
                source: kind.rawValue,
                lastSeen: seenAt,
                lastPosition: nil,
                lastPositionAge: nil,
                headingChangeDegreesPerSecond: nil
            )
        }
    }
}

@MainActor
final class AircraftDataFetcher: ObservableObject {
    @Published var aircrafts: [Aircraft] = []
    @Published var trails: [String: [CLLocationCoordinate2D]] = [:]
    @Published var lastSource: String = "Unavailable"
    @Published var lastError: String?
    @Published var lastRefresh: Date?

    private let providers: [AircraftProvider] = [
        AirplanesLiveProvider(),
        ADSBLolProvider(),
        OpenSkyProvider()
    ]
    private let providerPriority: [String: Int] = [
        AircraftProviderKind.airplanesLive.rawValue: 0,
        AircraftProviderKind.adsbLol.rawValue: 1,
        AircraftProviderKind.openSky.rawValue: 2
    ]
    private let staleAircraftTTL: TimeInterval = 150
    private let distantTrailPointLimit = 80
    private let nearAirportTrailPointLimit = 200
    private let retryCount = 1
    private let refreshInterval: TimeInterval

    private var lastKnown: [String: Aircraft] = [:]
    private var timer: Timer?
    private var displayTimer: Timer?
    private var task: Task<Void, Never>?
    private var motionSmoother = AircraftMotionSmoother()
    private var headingLogSignatures: [String: String] = [:]
    private var trailLogSignatures: [String: String] = [:]

    private var center: CLLocationCoordinate2D
    private var radiusNM: Double

    init(center: CLLocationCoordinate2D = .bgr,
         radiusNM: Double = 140,
         refreshInterval: TimeInterval = 10) {
        self.center = center
        self.radiusNM = radiusNM
        self.refreshInterval = refreshInterval

        Task { @MainActor in
            self.fetchNow()
        }

        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.fetchNow()
            }
        }

        displayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.publishSmoothedAircrafts()
            }
        }
    }

    deinit {
        timer?.invalidate()
        displayTimer?.invalidate()
        task?.cancel()
    }

    @discardableResult
    func updateQuery(center: CLLocationCoordinate2D, radiusNM: Double) -> Bool {
        let movedEnough =
            abs(center.latitude - self.center.latitude) > 0.01 ||
            abs(center.longitude - self.center.longitude) > 0.01
        let resizedEnough = abs(radiusNM - self.radiusNM) > 5

        guard movedEnough || resizedEnough else { return false }

        self.center = center
        self.radiusNM = radiusNM
        fetchNow()
        return true
    }

    func fetchNow() {
        task?.cancel()
        task = Task { await fetchWithFallback() }
    }

    private func fetchWithFallback() async {
        let refreshStart = Date()
        var merged: [String: Aircraft] = [:]
        var successes: [String] = []
        var failures: [String] = []

        for provider in providers {
            do {
                let planes = try await fetch(provider: provider)
                successes.append("\(provider.kind.rawValue) \(planes.count)")
                merge(planes, into: &merged)
            } catch {
                failures.append("\(provider.kind.rawValue): \(error.localizedDescription)")
            }
        }

        if merged.isEmpty {
            pruneStaleAircraft(reference: refreshStart)
            updateTrails(with: Array(lastKnown.values))
            motionSmoother.ingest(
                snapshot: Array(lastKnown.values),
                at: refreshStart,
                interpolationInterval: refreshInterval
            )
            publishSmoothedAircrafts(reference: refreshStart)
            lastSource = aircrafts.isEmpty ? "Unavailable" : "Cached free feeds"
            lastError = failures.isEmpty ? "No aircraft returned" : failures.joined(separator: " | ")
            lastRefresh = refreshStart
            log("all providers failed; cached aircraft count=\(aircrafts.count)")
            return
        }

        let resolvedAircraft = merged.mapValues { aircraft in
            AircraftHeadingResolver.aircraftWithResolvedHeading(
                aircraft,
                previousAircraft: lastKnown[aircraft.icao24],
                targetCoordinate: center
            )
        }

        for aircraft in resolvedAircraft.values {
            lastKnown[aircraft.icao24] = aircraft
            logHeadingIfNeeded(aircraft)
        }

        pruneStaleAircraft(reference: refreshStart)
        updateTrails(with: Array(lastKnown.values))
        motionSmoother.ingest(
            snapshot: Array(lastKnown.values),
            at: refreshStart,
            interpolationInterval: refreshInterval
        )

        publishSmoothedAircrafts(reference: refreshStart)
        lastSource = successes.joined(separator: " • ")
        lastError = failures.isEmpty ? nil : "Fallback active: \(failures.joined(separator: " | "))"
        lastRefresh = refreshStart

        log("refresh complete; active aircraft=\(aircrafts.count); sources=\(lastSource)")
    }

    private func fetch(provider: AircraftProvider) async throws -> [Aircraft] {
        var lastFailure: Error?

        for attempt in 0...retryCount {
            do {
                try Task.checkCancellation()
                return try await provider.fetch(center: center, radiusNM: radiusNM)
            } catch {
                lastFailure = error
                if attempt < retryCount {
                    log("\(provider.kind.rawValue) retry \(attempt + 1) after error: \(error.localizedDescription)")
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
        }

        throw lastFailure ?? URLError(.cannotLoadFromNetwork)
    }

    private func merge(_ planes: [Aircraft], into merged: inout [String: Aircraft]) {
        for aircraft in planes {
            if let existing = merged[aircraft.icao24] {
                if shouldReplace(existing: existing, with: aircraft) {
                    merged[aircraft.icao24] = aircraft
                }
            } else {
                merged[aircraft.icao24] = aircraft
            }
        }
    }

    private func shouldReplace(existing: Aircraft, with candidate: Aircraft) -> Bool {
        let existingPriority = providerPriority[existing.source, default: Int.max]
        let candidatePriority = providerPriority[candidate.source, default: Int.max]

        if candidatePriority != existingPriority {
            return candidatePriority < existingPriority
        }

        let candidateQuality =
            (candidate.registration == nil ? 0 : 1) +
            (candidate.typeCode == nil ? 0 : 1) +
            (candidate.speedKnots == nil ? 0 : 1) +
            (candidate.operatorName == nil ? 0 : 1) +
            (candidate.lastPosition == nil ? 0 : 1)

        let existingQuality =
            (existing.registration == nil ? 0 : 1) +
            (existing.typeCode == nil ? 0 : 1) +
            (existing.speedKnots == nil ? 0 : 1) +
            (existing.operatorName == nil ? 0 : 1) +
            (existing.lastPosition == nil ? 0 : 1)

        if candidateQuality != existingQuality {
            return candidateQuality > existingQuality
        }

        return candidate.lastSeen > existing.lastSeen
    }

    private func pruneStaleAircraft(reference: Date) {
        lastKnown = lastKnown.filter { reference.timeIntervalSince($0.value.lastSeen) <= staleAircraftTTL }
    }

    private func updateTrails(with aircraft: [Aircraft]) {
        let activeIDs = Set(aircraft.map(\.icao24))
        trails = trails.filter { activeIDs.contains($0.key) }

        for plane in aircraft {
            var trail = trails[plane.icao24] ?? []

            if trail.isEmpty,
               let lastPosition = plane.lastPosition,
               (plane.lastPositionAge ?? 0) <= 120 {
                append(lastPosition, to: &trail, minimumDistance: 0)
            }

            let distanceToQueryCenter = distanceMeters(from: plane.coordinate, to: center)
            let minimumTrailSpacing = trailMinimumSpacingMeters(distanceToQueryCenter: distanceToQueryCenter)
            append(plane.coordinate, to: &trail, minimumDistance: minimumTrailSpacing)

            let pointLimit = trailPointLimit(distanceToQueryCenter: distanceToQueryCenter)
            if trail.count > pointLimit {
                trail.removeFirst(trail.count - pointLimit)
            }

            trails[plane.icao24] = trail
            logTrailIfNeeded(plane, pointCount: trail.count, distanceToQueryCenter: distanceToQueryCenter)
        }
    }

    private func append(_ coordinate: CLLocationCoordinate2D,
                        to trail: inout [CLLocationCoordinate2D],
                        minimumDistance: CLLocationDistance) {
        if let last = trail.last,
           distanceMeters(from: last, to: coordinate) < minimumDistance {
            return
        }
        trail.append(coordinate)
    }

    private func trailMinimumSpacingMeters(distanceToQueryCenter: CLLocationDistance) -> CLLocationDistance {
        let distanceNM = distanceToQueryCenter / 1852

        if distanceNM <= 2 {
            return 20
        }

        if distanceNM <= 10 {
            return 80
        }

        return 1_200
    }

    private func trailPointLimit(distanceToQueryCenter: CLLocationDistance) -> Int {
        let distanceNM = distanceToQueryCenter / 1852

        if distanceNM <= 10 {
            return nearAirportTrailPointLimit
        }

        return distantTrailPointLimit
    }

    private func logTrailIfNeeded(_ aircraft: Aircraft,
                                  pointCount: Int,
                                  distanceToQueryCenter: CLLocationDistance) {
        let nearAirport = distanceToQueryCenter / 1852 <= 10
        let simplified = !nearAirport
        let callsign = aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
        let signature = "\(pointCount)|\(nearAirport)|\(simplified)"

        guard trailLogSignatures[aircraft.icao24] != signature else { return }
        trailLogSignatures[aircraft.icao24] = signature

        print("[Trail] flight=\(callsign) points=\(pointCount) nearAirport=\(nearAirport) simplified=\(simplified)")
    }

    private func sortedAircraft(_ aircraft: [Aircraft]) -> [Aircraft] {
        aircraft.sorted { lhs, rhs in
            let left = lhs.callsign ?? lhs.registration ?? lhs.icao24
            let right = rhs.callsign ?? rhs.registration ?? rhs.icao24
            return left < right
        }
    }

    private func publishSmoothedAircrafts(reference: Date = Date()) {
        aircrafts = sortedAircraft(motionSmoother.aircraft(at: reference))
    }

    private func log(_ message: String) {
        print("[Radar] \(message)")
    }

    private func logHeadingIfNeeded(_ aircraft: Aircraft) {
        guard let heading = aircraft.displayHeading else { return }

        let calibration = aircraft.renderAsset?.visualCalibration ?? .default2D
        let finalRotation = AircraftVisualCalibrationStore.displayRotationDegrees(
            headingDegrees: heading,
            calibration: calibration
        )
        let callsign = aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
        let type = aircraft.typeCode ?? aircraft.typeDescription ?? "unknown"
        let speed = aircraft.speedKnots.map { "\(Int(round($0)))kt" } ?? "unknown"
        let signature = [
            "\(Int(round(heading)))",
            aircraft.headingSource.rawValue,
            "\(Int(round(calibration.noseDirectionAtZeroDegrees)))",
            "\(Int(round(finalRotation)))",
            speed
        ].joined(separator: "|")

        guard headingLogSignatures[aircraft.icao24] != signature else { return }
        headingLogSignatures[aircraft.icao24] = signature

        print("[AircraftHeading] flight=\(callsign) type=\(type) rawHeading=\(Int(round(heading))) source=\(aircraft.headingSource.rawValue) calibrationNose=\(Int(round(calibration.noseDirectionAtZeroDegrees))) correction=\(Int(round(calibration.extraYawCorrectionDegrees))) finalRotation=\(Int(round(finalRotation))) speed=\(speed)")

        if let movementBearing = aircraft.movementBearingDegrees {
            let delta = abs(AircraftHeadingResolver.shortestAngleDelta(from: movementBearing, to: heading))
            if delta > 45 {
                print("[PlaneIconDirection BUG] aircraft=\(callsign) icon does not match movement. movement=\(Int(round(movementBearing))) visual=\(Int(round(heading))) delta=\(Int(round(delta)))")
            }
        }
    }
}
