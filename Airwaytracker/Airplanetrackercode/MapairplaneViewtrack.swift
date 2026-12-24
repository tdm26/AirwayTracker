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
import Combine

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
    /// Transponder code, e.g. "1200" or "7700".
    var squawk: String? = nil
    var source: String
    var lastSeen: Date
    var lastPosition: CLLocationCoordinate2D?
    var lastPositionAge: TimeInterval?
    var headingChangeDegreesPerSecond: Double?
    var displayHeadingDegrees: Double?
    var headingSource: HeadingSource = .unavailable
    var headingConfidence: HeadingConfidence = .unavailable
    var movementBearingDegrees: Double?
    /// What the plane's own transponder says; nil when the feed doesn't say.
    var isOnGround: Bool? = nil
    var yearBuilt: Int? = nil
    /// When the position was actually measured (fetch time minus the feed's
    /// reported position age). Used to prefer the freshest report across feeds.
    var positionTimestamp: Date? = nil
    /// Feeds whose position for this aircraft agreed with the one shown.
    /// Two or more means the position was cross-checked.
    var confirmingSources: [String] = []

    var isCrossChecked: Bool { confirmingSources.count >= 2 }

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

// Plain value type; safe to hand between the feed tasks and the main actor.
extension Aircraft: @unchecked Sendable {}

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
                maxChangeDegrees: result.source == .movementBearing ? 45 : 90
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

protocol AircraftProvider: Sendable {
    var feed: RadarFeed { get }
    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft]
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
    let isOnGround: Bool?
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
    let squawk: String?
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
        case squawk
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
        // alt_baro is a number in the air and the word "ground" on the ground.
        if let text = try? container.decodeIfPresent(String.self, forKey: .alt_baro) {
            isOnGround = text == "ground" ? true : nil
        } else {
            isOnGround = alt_baro == nil ? nil : false
        }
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
        squawk = try? container.decodeIfPresent(String.self, forKey: .squawk)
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

/// Older positions than this are discarded by every feed.
private let maxUsablePositionAge: TimeInterval = 300

private func makeAircraft(from sourceAircraft: ADSBXAircraft,
                          provider: RadarFeed,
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

    // Positions older than 5 minutes are not "live" any more; drop them instead
    // of drawing the aircraft somewhere it left long ago. (Younger-but-old
    // positions are still flagged as stale by the flight card.)
    let positionAge = max(0, sourceAircraft.seen_pos ?? 0)
    if positionAge > maxUsablePositionAge { return nil }

    var aircraft = Aircraft(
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
    aircraft.squawk = sourceAircraft.squawk
    aircraft.isOnGround = sourceAircraft.isOnGround
    aircraft.positionTimestamp = seenAt.addingTimeInterval(-positionAge)
    aircraft.confirmingSources = [provider.rawValue]
    return aircraft
}

func decodeAircraft(_ data: Data, from feed: RadarFeed) throws -> [Aircraft] {
    let decoded = try JSONDecoder().decode(ADSBXResponse.self, from: data)
    let seenAt = Date()
    return decoded.aircraft.compactMap { makeAircraft(from: $0, provider: feed, seenAt: seenAt) }
}

struct ADSBFiProvider: AircraftProvider {
    let feed: RadarFeed = .adsbFi

    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft] {
        let radius = min(250, max(40, Int(radiusNM.rounded())))
        let url = URL(string: "https://opendata.adsb.fi/api/v3/lat/\(center.latitude)/lon/\(center.longitude)/dist/\(radius)")!
        return try decodeAircraft(await RadarFeedGate.shared.data(from: url, feed: feed, isRadar: true), from: feed)
    }
}

struct ADSBLolProvider: AircraftProvider {
    let feed: RadarFeed = .adsbLol

    func fetch(center: CLLocationCoordinate2D,
               radiusNM: Double) async throws -> [Aircraft] {
        let radius = min(250, max(40, Int(radiusNM.rounded())))
        let url = URL(string: "https://api.adsb.lol/v2/point/\(center.latitude)/\(center.longitude)/\(radius)")!
        return try decodeAircraft(await RadarFeedGate.shared.data(from: url, feed: feed, isRadar: true), from: feed)
    }
}

/// Finds one plane anywhere in the world, not just inside the radar circle
/// around BGR. Flight cards use it for inbound flights that are still far
/// away (e.g. an E175 halfway from DCA), which the shared BGR feed can't see.
/// The radar ID (worked out from the tail number when we have it) is tried
/// first because it's exact, then each callsign the flight may be using.
enum AircraftWorldLookup {
    /// `origin` guards against a callsign match on the wrong flight: Republic
    /// flies for three airlines, so the same number can be another route.
    static func find(
        registration: String?,
        hex: String?,
        callsigns: [String],
        origin: CLLocationCoordinate2D?
    ) async -> Aircraft? {
        var searches: [(kind: String, value: String)] = []
        if let hex = AircraftDatabase.shared.hex(registration: registration) ?? hex?.lowercased(), !hex.isEmpty {
            searches.append(("hex", hex))
        }
        searches += callsigns.map { ("callsign", $0) }

        for feed in RadarFeed.allowed(isPaidApp: PaidTier.isEnabled) {
            // adsb.lol counts requests per day, so it only gets the best guesses.
            for search in feed == .adsbLol ? Array(searches.prefix(2)) : searches {
                if Task.isCancelled { return nil }
                guard let value = search.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                      let url = URL(string: address(feed: feed, kind: search.kind, value: value)) else { continue }
                do {
                    let data = try await RadarFeedGate.shared.data(from: url, feed: feed, isRadar: false)
                    let found = try decodeAircraft(data, from: feed)
                        .filter { search.kind == "hex" || isOnTheWay($0, from: origin) }
                        // Newest position first, in case a callsign matched two planes.
                        .max { ($0.positionTimestamp ?? .distantPast) < ($1.positionTimestamp ?? .distantPast) }
                    if let found { return found.filledFromDatabase() }
                } catch RadarFeedError.badStatus(404) {
                    continue // not flying right now
                } catch {
                    break // this feed is unavailable; try the next one
                }
            }
        }
        return nil
    }

    private static func address(feed: RadarFeed, kind: String, value: String) -> String {
        switch feed {
        case .adsbFi: return "https://opendata.adsb.fi/api/v2/\(kind)/\(value)"
        case .adsbLol: return "https://api.adsb.lol/v2/\(kind)/\(value)"
        }
    }

    private static func isOnTheWay(_ aircraft: Aircraft, from origin: CLLocationCoordinate2D?) -> Bool {
        guard let origin else { return true }
        let whole = distanceMeters(from: origin, to: .bgr)
        let viaPlane = distanceMeters(from: origin, to: aircraft.coordinate) + distanceMeters(from: aircraft.coordinate, to: .bgr)
        return viaPlane <= whole * 1.35 + 150_000
    }
}

extension Aircraft {
    /// Adds what the live feeds leave out: tail, type, build year, and the
    /// name of the airline really flying it.
    func filledFromDatabase(_ database: AircraftDatabase = .shared) -> Aircraft {
        var result = self
        let record = database.record(hex: icao24)
        if result.registration == nil { result.registration = normalizedRegistration(record?.registration) }
        if result.typeCode == nil { result.typeCode = record?.typeCode }
        if result.typeDescription == nil { result.typeDescription = record?.typeName }
        result.yearBuilt = record?.yearBuilt
        // The callsign names the airline; the feeds name the owner, which for
        // a leased jet is a bank.
        result.operatorName = database.airlineName(callsign: callsign) ?? result.operatorName ?? record?.operatorName
        return result
    }
}

@MainActor
final class AircraftDataFetcher: ObservableObject {
    /// One radar feed around Bangor shared by every flight card. Each card used to
    /// create its own fetcher, so a list of 20 flights fired 60 requests every 10 s,
    /// which got the free feeds to rate-limit us and made live matches drop out.
    static let shared = AircraftDataFetcher(pausesWithoutConsumers: true)

    @Published var aircrafts: [Aircraft] = []
    @Published var trails: [String: [CLLocationCoordinate2D]] = [:]
    /// Altitude (meters) at each point of `trails`, same order and count,
    /// so the map can color the flown path by altitude.
    @Published var trailAltitudes: [String: [Double?]] = [:]
    @Published var lastSource: String = "Unavailable"
    @Published var lastError: String?
    @Published var lastRefresh: Date?

    private let providers: [AircraftProvider] = {
        let allowed = RadarFeed.allowed(isPaidApp: PaidTier.isEnabled)
        let all: [AircraftProvider] = [ADSBFiProvider(), ADSBLolProvider()]
        return all.filter { allowed.contains($0.feed) }
    }()
    private let providerPriority: [String: Int] = [
        RadarFeed.adsbFi.rawValue: 0,
        RadarFeed.adsbLol.rawValue: 1
    ]
    /// Each feed's latest answer. A feed that's only asked now and then still
    /// confirms positions in between.
    private var latestBatches: [RadarFeed: (planes: [Aircraft], at: Date)] = [:]
    private var lastAsked: [RadarFeed: Date] = [:]
    private var mainFeedWorking = true
    private let batchLifetime: TimeInterval = 75
    private let staleAircraftTTL: TimeInterval = 150
    // Enough points to keep the whole path flown while the app watches, so
    // turns and circles stay on the map like footprints in snow.
    private let distantTrailPointLimit = 1_500
    private let nearAirportTrailPointLimit = 1_500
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

    /// The shared feed stops polling when no flight card is on screen.
    private let pausesWithoutConsumers: Bool
    private var consumerCount = 0
    /// The map glides each plane to its next once-a-second position instead
    /// of jumping there. Off for the flight cards, which only read the numbers.
    private let animatesMotion: Bool
    private var activityObserver: AnyCancellable?

    init(center: CLLocationCoordinate2D = .bgr,
         radiusNM: Double = 140,
         refreshInterval: TimeInterval = 10,
         pausesWithoutConsumers: Bool = false,
         animatesMotion: Bool = false) {
        self.center = center
        self.radiusNM = radiusNM
        self.refreshInterval = refreshInterval
        self.pausesWithoutConsumers = pausesWithoutConsumers
        self.animatesMotion = animatesMotion

        // Read the aircraft database off the main thread, before it's needed.
        Task.detached(priority: .utility) { _ = AircraftDatabase.shared.count }

        Task { @MainActor [weak self] in
            // A feed that waits for a screen starts in beginUpdates() instead.
            guard let self, self.isWanted else { return }
            self.fetchNow()
        }

        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.refreshIfIdle()
            }
        }

        displayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.tickDisplay()
            }
        }
        // Small timing slack lets iOS group these wake-ups with others (battery).
        timer?.tolerance = refreshInterval * 0.1
        displayTimer?.tolerance = 0.1

        // Catch up right away when the app is opened again.
        activityObserver = AppActivity.shared.$isActive
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] active in
                guard active else { return }
                Task { @MainActor in self?.catchUpIfStale() }
            }
    }

    /// True while something on screen is showing this feed and the app is open.
    /// Nothing is downloaded or redrawn otherwise.
    private var isWanted: Bool {
        guard AppActivity.shared.isActive else { return false }
        return !pausesWithoutConsumers || consumerCount > 0
    }

    private var isStale: Bool {
        lastRefresh.map { Date().timeIntervalSince($0) > refreshInterval } ?? true
    }

    private func catchUpIfStale() {
        guard isWanted, isStale, !isFetching else { return }
        fetchNow()
    }

    /// Once a second: move each plane a step along its path between radar fixes.
    private func tickDisplay() {
        guard isWanted, !aircrafts.isEmpty || !lastKnown.isEmpty else { return }
        if animatesMotion {
            // A linear one-second animation, so the map slides the plane the
            // whole way to its next step and it never stops between ticks.
            withAnimation(.linear(duration: 1)) {
                publishSmoothedAircrafts()
            }
        } else {
            publishSmoothedAircrafts()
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

        // The old answers are for somewhere else.
        latestBatches = [:]
        lastAsked = [:]
        self.center = center
        self.radiusNM = radiusNM
        fetchNow()
        return true
    }

    /// Starts a fresh fetch, cancelling one in flight (used when the map moves).
    func fetchNow() {
        task?.cancel()
        isFetching = true
        fetchGeneration += 1
        let generation = fetchGeneration
        task = Task { [weak self] in
            await self?.fetchWithFallback()
            // A cancelled older fetch must not clear the flag of the one that replaced it.
            if self?.fetchGeneration == generation {
                self?.isFetching = false
            }
        }
    }

    private var fetchGeneration = 0

    /// Timer tick: only start a fetch when the previous one has finished. Cancelling
    /// on every tick meant a slow feed (8 s timeout + retry) never got to finish.
    private func refreshIfIdle() {
        guard !isFetching, isWanted else { return }
        fetchNow()
    }

    /// Call from `onAppear` of a view that shows live positions.
    func beginUpdates() {
        consumerCount += 1
        if consumerCount == 1 {
            catchUpIfStale()
        }
    }

    /// Call from `onDisappear` of the same view.
    func endUpdates() {
        consumerCount = max(0, consumerCount - 1)
    }

    private var isFetching = false

    private func fetchWithFallback() async {
        let refreshStart = Date()
        var successes: [String] = []
        var failures: [String] = []
        var batches: [[Aircraft]] = []

        // Ask every feed that's due, at the same time.
        let mainFeed = providers.first?.feed
        var due: [AircraftProvider] = []
        for provider in providers where await isDue(provider.feed, now: refreshStart) {
            due.append(provider)
        }
        var results = await ask(due)
        if Task.isCancelled { return }

        if let mainFeed, let answer = results.first(where: { $0.0 == mainFeed }) {
            if case .success = answer.1 { mainFeedWorking = true } else { mainFeedWorking = false }
        }
        // The main feed just failed: don't wait a round to try the other one.
        if !mainFeedWorking {
            let asked = Set(due.map(\.feed))
            var backups: [AircraftProvider] = []
            for provider in providers where !asked.contains(provider.feed) {
                if await isDue(provider.feed, now: refreshStart) { backups.append(provider) }
            }
            results += await ask(backups)
            if Task.isCancelled { return }
        }

        for (feed, result) in results.sorted(by: {
            providerPriority[$0.0.rawValue, default: Int.max] < providerPriority[$1.0.rawValue, default: Int.max]
        }) {
            switch result {
            case .success(let planes):
                latestBatches[feed] = (planes, refreshStart)
            case .failure(let error):
                failures.append("\(feed.rawValue): \(error.localizedDescription)")
            }
        }

        // Nothing was due this time, so keep what's on screen.
        if results.isEmpty { return }

        latestBatches = latestBatches.filter { refreshStart.timeIntervalSince($0.value.at) <= batchLifetime }
        for provider in providers {
            guard let batch = latestBatches[provider.feed] else { continue }
            successes.append("\(provider.feed.rawValue) \(batch.planes.count)")
            batches.append(batch.planes)
        }

        let merged = crossCheckedMerge(batches).mapValues { $0.filledFromDatabase() }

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
            // The minute-old double-check must not pull a plane back to where it was.
            if let shown = lastKnown[aircraft.icao24]?.positionTimestamp,
               let measured = aircraft.positionTimestamp,
               measured < shown.addingTimeInterval(-1) { continue }
            lastKnown[aircraft.icao24] = aircraft
            logHeadingIfNeeded(aircraft)
        }

        pruneStaleAircraft(reference: refreshStart)
        updateTrails(with: Array(lastKnown.values))
        motionSmoother.ingest(
            snapshot: Array(lastKnown.values),
            at: Date(),
            interpolationInterval: await secondsToNextAnswer()
        )

        publishSmoothedAircrafts()
        EmergencyAlertCenter.shared.check(Array(resolvedAircraft.values))
        lastSource = successes.joined(separator: " • ")
        lastError = failures.isEmpty ? nil : "Fallback active: \(failures.joined(separator: " | "))"
        lastRefresh = refreshStart

        log("refresh complete; active aircraft=\(aircrafts.count); sources=\(lastSource)")
    }

    private func isDue(_ feed: RadarFeed, now: Date) async -> Bool {
        guard let asked = lastAsked[feed] else { return true }
        let interval = RadarPacing.interval(
            for: feed,
            mainFeedWorking: mainFeedWorking && providers.first?.feed != feed,
            usedToday: await RadarFeedGate.shared.usedToday(feed),
            refreshInterval: refreshInterval
        )
        // The timer isn't exact; half a second early still counts.
        return now.timeIntervalSince(asked) >= interval - 0.5
    }

    /// How long planes have to glide before the next real position arrives.
    private func secondsToNextAnswer() async -> TimeInterval {
        guard !mainFeedWorking || providers.first?.feed == .adsbLol else { return refreshInterval }
        return RadarPacing.interval(
            for: .adsbLol,
            mainFeedWorking: false,
            usedToday: await RadarFeedGate.shared.usedToday(.adsbLol),
            refreshInterval: refreshInterval
        )
    }

    private func ask(_ providers: [AircraftProvider]) async -> [(RadarFeed, Result<[Aircraft], Error>)] {
        let queryCenter = center
        let queryRadius = radiusNM
        let retries = retryCount
        for provider in providers { lastAsked[provider.feed] = Date() }

        return await withTaskGroup(of: (RadarFeed, Result<[Aircraft], Error>).self) { group in
            for provider in providers {
                group.addTask {
                    do {
                        let planes = try await AircraftDataFetcher.fetch(
                            provider: provider,
                            center: queryCenter,
                            radiusNM: queryRadius,
                            retryCount: retries
                        )
                        return (provider.feed, .success(planes))
                    } catch {
                        return (provider.feed, .failure(error))
                    }
                }
            }

            var collected: [(RadarFeed, Result<[Aircraft], Error>)] = []
            for await result in group {
                collected.append(result)
            }
            return collected
        }
    }

    nonisolated private static func fetch(
        provider: AircraftProvider,
        center: CLLocationCoordinate2D,
        radiusNM: Double,
        retryCount: Int
    ) async throws -> [Aircraft] {
        var lastFailure: Error?

        for attempt in 0...retryCount {
            do {
                try Task.checkCancellation()
                return try await provider.fetch(center: center, radiusNM: radiusNM)
            } catch {
                lastFailure = error
                // The feed answered no; asking again right away only makes it worse.
                if error is CancellationError || error is RadarFeedError { break }
                if attempt < retryCount {
                    print("[Radar] \(provider.feed.rawValue) retry \(attempt + 1) after error: \(error.localizedDescription)")
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
        }

        throw lastFailure ?? URLError(.cannotLoadFromNetwork)
    }

    // MARK: - Cross-checking the feeds

    /// Combines what every feed reported. For each aircraft we:
    /// 1. prefer the most recently measured position (not just a fixed feed order),
    /// 2. throw out a position that disagrees with the other feeds (a glitchy report),
    /// 3. fill gaps (tail, type, operator, speed) from the other feeds,
    /// 4. remember which feeds agreed, so the UI can show "Confirmed by 2 feeds".
    private func crossCheckedMerge(_ batches: [[Aircraft]]) -> [String: Aircraft] {
        var grouped: [String: [Aircraft]] = [:]
        for batch in batches {
            for aircraft in batch {
                grouped[aircraft.icao24, default: []].append(aircraft)
            }
        }

        return grouped.mapValues { reports in
            reconcile(reports)
        }
    }

    private func reconcile(_ reports: [Aircraft]) -> Aircraft {
        let ordered = reports.sorted { lhs, rhs in
            let lt = lhs.positionTimestamp ?? lhs.lastSeen
            let rt = rhs.positionTimestamp ?? rhs.lastSeen
            if abs(lt.timeIntervalSince(rt)) > 1 { return lt > rt }
            return providerPriority[lhs.source, default: Int.max] < providerPriority[rhs.source, default: Int.max]
        }

        guard ordered.count > 1 else { return ordered[0] }

        // Freshest report that at least one other feed agrees with. When no two
        // feeds agree we fall back to the freshest one.
        let primary = ordered.first { candidate in
            ordered.contains { other in
                other.source != candidate.source && positionsAgree(candidate, other)
            }
        } ?? ordered[0]

        var result = primary
        let agreeing = ordered.filter { $0.source == primary.source || positionsAgree(primary, $0) }
        result.confirmingSources = Array(Set(agreeing.map(\.source))).sorted {
            providerPriority[$0, default: Int.max] < providerPriority[$1, default: Int.max]
        }

        for other in ordered where other.source != primary.source {
            if result.callsign == nil { result.callsign = other.callsign }
            if result.registration == nil { result.registration = other.registration }
            if result.typeCode == nil { result.typeCode = other.typeCode }
            if result.typeDescription == nil { result.typeDescription = other.typeDescription }
            if result.operatorName == nil { result.operatorName = other.operatorName }
            if result.category == nil { result.category = other.category }
            if result.emergency == nil || result.emergency == "none" {
                if let emergency = other.emergency, emergency != "none" { result.emergency = emergency }
            }
            // Keep an emergency code if any feed reports one.
            if result.squawk == nil || (result.emergencySquawk == nil && other.emergencySquawk != nil) {
                if let squawk = other.squawk { result.squawk = squawk }
            }

            // Kinematics only from feeds whose position agreed with ours.
            guard positionsAgree(primary, other) else { continue }
            if result.isOnGround == nil { result.isOnGround = other.isOnGround }
            if result.altitude == nil { result.altitude = other.altitude }
            if result.speedKnots == nil { result.speedKnots = other.speedKnots }
            if result.verticalRateFPM == nil { result.verticalRateFPM = other.verticalRateFPM }
            if result.heading == nil { result.heading = other.heading }
            if result.trueHeading == nil { result.trueHeading = other.trueHeading }
            if result.lastPosition == nil { result.lastPosition = other.lastPosition }
        }

        return result
    }

    /// Two reports agree when they're within ~1.5 NM of each other after allowing
    /// for how far the aircraft could move between the two measurement times.
    private func positionsAgree(_ lhs: Aircraft, _ rhs: Aircraft) -> Bool {
        let lt = lhs.positionTimestamp ?? lhs.lastSeen
        let rt = rhs.positionTimestamp ?? rhs.lastSeen
        let seconds = abs(lt.timeIntervalSince(rt))
        let speed = max(lhs.speedKnots ?? 0, rhs.speedKnots ?? 0, 250)
        let allowanceNM = 1.5 + speed * seconds / 3600 * 1.2
        return distanceMeters(from: lhs.coordinate, to: rhs.coordinate) / 1852 <= allowanceNM
    }

    private func pruneStaleAircraft(reference: Date) {
        lastKnown = lastKnown.filter { reference.timeIntervalSince($0.value.lastSeen) <= staleAircraftTTL }
    }

    private func updateTrails(with aircraft: [Aircraft]) {
        let activeIDs = Set(aircraft.map(\.icao24))
        trails = trails.filter { activeIDs.contains($0.key) }
        trailAltitudes = trailAltitudes.filter { activeIDs.contains($0.key) }

        for plane in aircraft {
            var trail = trails[plane.icao24] ?? []
            var altitudes = trailAltitudes[plane.icao24] ?? []
            if altitudes.count != trail.count {
                altitudes = Array(repeating: nil, count: trail.count)
            }

            if trail.isEmpty,
               let lastPosition = plane.lastPosition,
               (plane.lastPositionAge ?? 0) <= 120,
               append(lastPosition, to: &trail, minimumDistance: 0) {
                altitudes.append(plane.altitude)
            }

            let distanceToQueryCenter = distanceMeters(from: plane.coordinate, to: center)
            let minimumTrailSpacing = trailMinimumSpacingMeters(distanceToQueryCenter: distanceToQueryCenter)
            if append(plane.coordinate, to: &trail, minimumDistance: minimumTrailSpacing) {
                altitudes.append(plane.altitude)
            }

            let pointLimit = trailPointLimit(distanceToQueryCenter: distanceToQueryCenter)
            if trail.count > pointLimit {
                trail.removeFirst(trail.count - pointLimit)
                altitudes.removeFirst(max(0, altitudes.count - pointLimit))
            }

            trails[plane.icao24] = trail
            trailAltitudes[plane.icao24] = altitudes
            logTrailIfNeeded(plane, pointCount: trail.count, distanceToQueryCenter: distanceToQueryCenter)
        }
    }

    @discardableResult
    private func append(_ coordinate: CLLocationCoordinate2D,
                        to trail: inout [CLLocationCoordinate2D],
                        minimumDistance: CLLocationDistance) -> Bool {
        if let last = trail.last,
           distanceMeters(from: last, to: coordinate) < minimumDistance {
            return false
        }
        trail.append(coordinate)
        return true
    }

    private func trailMinimumSpacingMeters(distanceToQueryCenter: CLLocationDistance) -> CLLocationDistance {
        let distanceNM = distanceToQueryCenter / 1852

        if distanceNM <= 2 {
            return 20
        }

        if distanceNM <= 10 {
            return 80
        }

        // Close enough spacing that a turn draws as a curve, not a corner.
        return 300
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
