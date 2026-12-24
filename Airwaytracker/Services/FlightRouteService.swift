//
//  FlightRouteService.swift
//  Airwaytracker
//
//  Looks up where a flight is coming from and going to by its callsign, so
//  the map can draw a line from the origin airport and on to the
//  destination when a plane is tapped.
//
//  Free sources, no API key, tried in order:
//    1. Virtual Radar Server's route list (public domain), served as one small
//       file per callsign by adsb.lol. It doesn't count against the radar limit.
//    2. adsbdb.com's callsign database.
//
//  Many Bangor flights are out-and-back under one callsign (PHL, BGR, PHL),
//  so every stop is kept and the leg being flown is picked from where the
//  plane is and which way it's heading. Routes come from schedules and can be
//  out of date, so a leg only counts when the plane is really along it.
//

import Combine
import CoreLocation
import Foundation

struct FlightRouteAirport: Hashable {
    let code: String
    let name: String
    let city: String
    let coordinate: CLLocationCoordinate2D

    static func == (lhs: FlightRouteAirport, rhs: FlightRouteAirport) -> Bool {
        lhs.code == rhs.code
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(code)
    }
}

struct FlightRoute: Hashable {
    let origin: FlightRouteAirport
    let destination: FlightRouteAirport

    var label: String { "\(origin.code) → \(destination.code)" }

    /// True when the plane is roughly on the way from origin to destination.
    /// Catches stale database routes (a callsign reused for another leg).
    func isPlausible(for position: CLLocationCoordinate2D) -> Bool {
        let leg = Self.meters(origin.coordinate, destination.coordinate)
        let viaPlane = Self.meters(origin.coordinate, position) + Self.meters(position, destination.coordinate)
        return viaPlane <= leg * 1.35 + 150_000
    }

    /// Degrees between the way the plane is heading and the way to the
    /// destination: near 0 flying there, near 180 flying away from it.
    func headingError(from position: CLLocationCoordinate2D, track: Double) -> Double {
        let lat1 = position.latitude * .pi / 180
        let lat2 = destination.coordinate.latitude * .pi / 180
        let deltaLon = (destination.coordinate.longitude - position.longitude) * .pi / 180
        let y = sin(deltaLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLon)
        let bearing = atan2(y, x) * 180 / .pi
        let difference = abs(bearing - track).truncatingRemainder(dividingBy: 360)
        return difference > 180 ? 360 - difference : difference
    }

    /// The flights between each pair of stops: PHL, BGR, PHL gives two.
    static func legs(through stops: [FlightRouteAirport]) -> [FlightRoute] {
        zip(stops, stops.dropFirst())
            .filter { $0.code != $1.code }
            .map { FlightRoute(origin: $0, destination: $1) }
    }

    /// The leg a plane is flying. `groups` are in order of trust; a later
    /// group is only used when no leg in the earlier ones fits.
    static func current(
        in groups: [[FlightRoute]],
        position: CLLocationCoordinate2D,
        track: Double?
    ) -> FlightRoute? {
        let plausible = groups.map { $0.filter { $0.isPlausible(for: position) } }
        if let track {
            for group in plausible {
                let ranked = group
                    .map { (route: $0, error: $0.headingError(from: position, track: track)) }
                    .filter { $0.error <= 100 }
                    .min { $0.error < $1.error }
                if let ranked { return ranked.route }
            }
        }
        return plausible.joined().first
    }

    static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}

@MainActor
final class FlightRouteService: ObservableObject {
    static let shared = FlightRouteService()

    /// Every leg flown under a callsign, in order.
    @Published private(set) var legs: [String: [FlightRoute]] = [:]

    private var inFlight: Set<String> = []
    /// Callsigns with no known route, and when we last asked.
    private var misses: [String: Date] = [:]
    private let missRetryInterval: TimeInterval = 30 * 60

    /// The leg that starts nearest where a plane took off.
    func route(for callsign: String?, departingFrom takeoff: CLLocationCoordinate2D?) -> FlightRoute? {
        guard let key = normalizedCallsign(callsign), let known = legs[key] else { return nil }
        guard let takeoff else { return known.count == 1 ? known[0] : nil }
        return known
            .map { (route: $0, distance: FlightRoute.meters($0.origin.coordinate, takeoff)) }
            .filter { $0.distance < 50_000 }
            .min { $0.distance < $1.distance }?
            .route
    }

    /// Best route for a plane at `position` flying along `track` degrees:
    /// BGR's own departures/arrivals board first (it's today's real schedule),
    /// then the online lookup. Only a leg the plane is actually on is returned.
    func route(for callsign: String?, near position: CLLocationCoordinate2D, track: Double?) -> FlightRoute? {
        let looked = normalizedCallsign(callsign).flatMap { legs[$0] } ?? []
        return FlightRoute.current(in: [boardRoutes(for: callsign), looked], position: position, track: track)
    }

    // MARK: - BGR board

    private var boardRouteCache: [String: (routes: [FlightRoute], at: Date)] = [:]

    /// Routes built from the BGR board rows with this callsign's flight number.
    private func boardRoutes(for callsign: String?) -> [FlightRoute] {
        guard let key = normalizedCallsign(callsign), key.count >= 4 else { return [] }
        if let cached = boardRouteCache[key], Date().timeIntervalSince(cached.at) < 60 {
            return cached.routes
        }

        let number = String(key.drop { $0.isLetter })
        let routes = FlightFetcher.boardMatches(flightNumber: number).compactMap { match -> FlightRoute? in
            guard let other = BGRRouteNetwork.airport(matchingBoardCity: match.city, airline: match.airline) else {
                return nil
            }
            let far = FlightRouteAirport(code: other.code, name: other.name, city: other.city, coordinate: other.coordinate)
            let bangor = FlightRouteAirport(
                code: "BGR",
                name: "Bangor International",
                city: "Bangor",
                coordinate: RadarAirport.bangor.coordinate
            )
            return match.isArrival
                ? FlightRoute(origin: far, destination: bangor)
                : FlightRoute(origin: bangor, destination: far)
        }
        boardRouteCache[key] = (routes, Date())
        return routes
    }

    func load(callsign: String?) async {
        guard let key = normalizedCallsign(callsign), key.count >= 3,
              key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return }
        if legs[key] != nil || inFlight.contains(key) { return }
        if let missedAt = misses[key], Date().timeIntervalSince(missedAt) < missRetryInterval { return }

        inFlight.insert(key)
        defer { inFlight.remove(key) }

        var stops = await Self.standingDataStops(callsign: key)
        if stops.count < 2 {
            stops = await Self.adsbdbStops(callsign: key)
        }
        let found = FlightRoute.legs(through: stops)
        guard !found.isEmpty else {
            misses[key] = Date()
            return
        }
        legs[key] = found
        print("[Route] \(key) \(stops.map(\.code).joined(separator: " → "))")
    }

    // MARK: - Lookups

    private static func fetch(_ address: String) async -> Data? {
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private static func standingDataStops(callsign: String) async -> [FlightRouteAirport] {
        let folder = callsign.prefix(2)
        guard let data = await fetch("https://vrs-standing-data.adsb.lol/routes/\(folder)/\(callsign).json") else { return [] }
        return standingDataStops(from: data)
    }

    nonisolated static func standingDataStops(from data: Data) -> [FlightRouteAirport] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let airports = root["_airports"] as? [[String: Any]] else { return [] }
        let stops = airports.compactMap(routeAirport(from:))
        // A stop we can't place would join two legs into one that isn't flown.
        return stops.count == airports.count ? stops : []
    }

    private static func adsbdbStops(callsign: String) async -> [FlightRouteAirport] {
        guard let data = await fetch("https://api.adsbdb.com/v0/callsign/\(callsign)"),
              let route = (try? JSONDecoder().decode(ADSBDBCallsignResponse.self, from: data))?.flightroute,
              let origin = route.origin.airport,
              let destination = route.destination.airport else { return [] }
        return [origin, route.midpoint?.airport, destination].compactMap { $0 }
    }

    nonisolated private static func routeAirport(from json: [String: Any]) -> FlightRouteAirport? {
        guard let latitude = (json["lat"] as? NSNumber)?.doubleValue,
              let longitude = (json["lon"] as? NSNumber)?.doubleValue ?? (json["lng"] as? NSNumber)?.doubleValue else {
            return nil
        }
        let iata = json["iata"] as? String
        let icao = json["icao"] as? String
        let code = (iata?.isEmpty == false ? iata : nil) ?? icao ?? "?"
        return FlightRouteAirport(
            code: code,
            name: json["name"] as? String ?? code,
            city: json["location"] as? String ?? "",
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        )
    }
}

// MARK: - adsbdb response

private struct ADSBDBCallsignResponse: Decodable {
    /// nil for unknown callsigns, which come back as {"response": "unknown callsign"}.
    let flightroute: Route?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let body = try? container.nestedContainer(keyedBy: BodyKeys.self, forKey: .response)
        flightroute = try? body?.decode(Route.self, forKey: .flightroute)
    }

    private enum CodingKeys: String, CodingKey {
        case response
    }

    private enum BodyKeys: String, CodingKey {
        case flightroute
    }

    struct Route: Decodable {
        let origin: Airport
        let midpoint: Airport?
        let destination: Airport
    }

    struct Airport: Decodable {
        let iata_code: String?
        let icao_code: String?
        let name: String?
        let municipality: String?
        let latitude: Double?
        let longitude: Double?

        var airport: FlightRouteAirport? {
            guard let latitude, let longitude else { return nil }
            let code = (iata_code?.isEmpty == false ? iata_code : nil) ?? icao_code ?? "?"
            return FlightRouteAirport(
                code: code,
                name: name ?? code,
                city: municipality ?? "",
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            )
        }
    }
}
