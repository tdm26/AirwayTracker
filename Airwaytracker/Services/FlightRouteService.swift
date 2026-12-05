//
//  FlightRouteService.swift
//  Airwaytracker
//
//  Looks up where a flight is coming from and going to by its callsign, so
//  the map can draw a line from the origin airport and on to the
//  destination when a plane is tapped. Uses adsbdb.com's free callsign
//  route database (no API key). Routes there are from schedules and can be
//  out of date, so a route is only kept when the plane is actually
//  somewhere between the two airports.
//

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

    private static func meters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}

@MainActor
final class FlightRouteService: ObservableObject {
    static let shared = FlightRouteService()

    @Published private(set) var routes: [String: FlightRoute] = [:]

    private var inFlight: Set<String> = []
    /// Callsigns with no known route, and when we last asked.
    private var misses: [String: Date] = [:]
    private let missRetryInterval: TimeInterval = 30 * 60

    func route(for callsign: String?) -> FlightRoute? {
        guard let key = normalizedCallsign(callsign), !key.isEmpty else { return nil }
        return routes[key]
    }

    /// Best route for a plane at `position`: BGR's own departures/arrivals
    /// board first (it's today's real schedule), then the online lookup.
    /// Only a route the plane is actually flying along is returned.
    func route(for callsign: String?, near position: CLLocationCoordinate2D) -> FlightRoute? {
        let candidates = boardRoutes(for: callsign) + [route(for: callsign)].compactMap { $0 }
        return candidates.first { $0.isPlausible(for: position) }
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

    func load(callsign: String?, position: CLLocationCoordinate2D? = nil) async {
        guard let key = normalizedCallsign(callsign), key.count >= 3 else { return }
        if routes[key] != nil || inFlight.contains(key) { return }
        if let missedAt = misses[key], Date().timeIntervalSince(missedAt) < missRetryInterval { return }

        guard let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(encoded)") else { return }

        inFlight.insert(key)
        defer { inFlight.remove(key) }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                await loadFromADSBLol(key: key, position: position)
                return
            }

            let decoded = try JSONDecoder().decode(ADSBDBCallsignResponse.self, from: data)
            guard let flightroute = decoded.flightroute,
                  let origin = flightroute.origin.airport,
                  let destination = flightroute.destination.airport else {
                await loadFromADSBLol(key: key, position: position)
                return
            }

            routes[key] = FlightRoute(origin: origin, destination: destination)
            print("[Route] \(key) \(origin.code) → \(destination.code)")
        } catch {
            print("[Route] adsbdb lookup failed for \(key): \(error.localizedDescription)")
            await loadFromADSBLol(key: key, position: position)
        }
    }

    /// Second opinion from adsb.lol's route database (also free, no key).
    private func loadFromADSBLol(key: String, position: CLLocationCoordinate2D?) async {
        guard let url = URL(string: "https://api.adsb.lol/api/0/routeset") else { return }
        var plane: [String: Any] = ["callsign": key]
        if let position {
            plane["lat"] = position.latitude
            plane["lng"] = position.longitude
        }

        do {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 10
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["planes": [plane]])
            let (data, response) = try await URLSession.shared.data(for: request)

            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let row = rows.first,
                  let airports = row["_airports"] as? [[String: Any]],
                  airports.count >= 2,
                  let origin = Self.routeAirport(from: airports[0]),
                  let destination = Self.routeAirport(from: airports[airports.count - 1]) else {
                misses[key] = Date()
                print("[Route] \(key) not found in adsb.lol either")
                return
            }

            routes[key] = FlightRoute(origin: origin, destination: destination)
            print("[Route] \(key) \(origin.code) → \(destination.code) (adsb.lol)")
        } catch {
            misses[key] = Date()
            print("[Route] adsb.lol lookup failed for \(key): \(error.localizedDescription)")
        }
    }

    private static func routeAirport(from json: [String: Any]) -> FlightRouteAirport? {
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
