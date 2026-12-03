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

    func load(callsign: String?) async {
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
                misses[key] = Date()
                return
            }

            let decoded = try JSONDecoder().decode(ADSBDBCallsignResponse.self, from: data)
            guard let flightroute = decoded.flightroute,
                  let origin = flightroute.origin.airport,
                  let destination = flightroute.destination.airport else {
                misses[key] = Date()
                return
            }

            routes[key] = FlightRoute(origin: origin, destination: destination)
            print("[Route] \(key) \(origin.code) → \(destination.code)")
        } catch {
            misses[key] = Date()
            print("[Route] lookup failed for \(key): \(error.localizedDescription)")
        }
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
