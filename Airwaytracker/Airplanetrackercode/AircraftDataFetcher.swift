//
//  AircraftDataFetcher.swift
//  Airwaytrack
//
//  Created by CodeU on 12/17/25.
//

import Foundation
import MapKit

struct RadarAirport: Identifiable, Hashable {
    let code: String?
    let name: String
    let city: String
    let state: String
    let latitude: Double
    let longitude: Double

    var id: String {
        if let code, !code.isEmpty {
            return code.uppercased()
        }
        return "\(name)|\(latitude)|\(longitude)"
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var displayCode: String {
        if let code, !code.isEmpty {
            return code.uppercased()
        }

        let words = name
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        return String(words.prefix(3).compactMap(\.first)).uppercased()
    }

    var displayName: String {
        "\(displayCode) • \(name)"
    }

    var subtitle: String {
        [city, state].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var searchIndex: String {
        "\(displayCode) \(name) \(subtitle)".uppercased()
    }

    var defaultRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 2.8, longitudeDelta: 2.8)
        )
    }
}

struct AirportGate {
    let name: String
    let coordinate: CLLocationCoordinate2D
    let terminalName: String?

    static func normalizedName(_ value: String) -> String {
        let alphanumeric = value
            .uppercased()
            .filter { $0.isLetter || $0.isNumber }

        guard !alphanumeric.isEmpty else { return "" }

        if alphanumeric.allSatisfy(\.isNumber) {
            return "GATE\(alphanumeric)"
        }

        return alphanumeric
    }
}

struct TaxiNode {
    let id: String
    let coordinate: CLLocationCoordinate2D
}

struct TaxiEdge {
    let fromNodeId: String
    let toNodeId: String
    let distanceMeters: Double
}

struct TaxiGraph {
    let nodes: [TaxiNode]
    let edges: [TaxiEdge]
}

struct AirportProfile {
    let airportCode: String
    let referenceCoordinate: CLLocationCoordinate2D
    let elevationFeet: Double
    let airportTimeZone: TimeZone
    let gates: [AirportGate]
    let taxiGraph: TaxiGraph?

    func gate(named rawGateName: String?) -> AirportGate? {
        guard let rawGateName else { return nil }
        let target = AirportGate.normalizedName(rawGateName)
        guard !target.isEmpty else { return nil }

        return gates.first {
            AirportGate.normalizedName($0.name) == target
        }
    }
}

enum AirportProfileStore {
    static func profile(for airportCode: String) -> AirportProfile? {
        let code = airportCode.uppercased()

        if let configured = configuredProfiles[code] {
            return configured
        }

        switch code {
        case "BGR":
            return fallbackBGRProfile
        default:
            return nil
        }
    }

    private static let configuredProfiles: [String: AirportProfile] = loadConfiguredProfiles()

    private static let fallbackBGRProfile = AirportProfile(
        airportCode: "BGR",
        referenceCoordinate: CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8281),
        elevationFeet: 192,
        airportTimeZone: TimeZone(identifier: "America/New_York") ?? .current,
        gates: [
            AirportGate(name: "Gate 1", coordinate: CLLocationCoordinate2D(latitude: 44.8070, longitude: -68.8198), terminalName: "BGR Terminal"),
            AirportGate(name: "Gate 2", coordinate: CLLocationCoordinate2D(latitude: 44.8072, longitude: -68.8204), terminalName: "BGR Terminal"),
            AirportGate(name: "Gate 3", coordinate: CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8210), terminalName: "BGR Terminal"),
            AirportGate(name: "Gate 4", coordinate: CLLocationCoordinate2D(latitude: 44.8076, longitude: -68.8216), terminalName: "BGR Terminal")
        ],
        taxiGraph: nil
    )

    private static func loadConfiguredProfiles() -> [String: AirportProfile] {
        let candidateURLs = [
            Bundle.main.url(forResource: "AirportProfiles", withExtension: "json", subdirectory: "Models"),
            Bundle.main.url(forResource: "AirportProfiles", withExtension: "json", subdirectory: "Resources/Models"),
            Bundle.main.url(forResource: "AirportProfiles", withExtension: "json")
        ].compactMap { $0 }

        for url in candidateURLs {
            do {
                let data = try Data(contentsOf: url)
                let decoded = try JSONDecoder().decode(AirportProfilesFile.self, from: data)
                let profiles = decoded.airports.reduce(into: [String: AirportProfile]()) { partialResult, config in
                    guard let profile = config.profile else { return }
                    partialResult[profile.airportCode.uppercased()] = profile
                }

                if profiles.isEmpty == false {
                    return profiles
                }
            } catch {
                print("[AirportProfile] Failed to load \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        return [:]
    }
}

private struct AirportProfilesFile: Decodable {
    let airports: [AirportProfileConfig]
}

private struct AirportProfileConfig: Decodable {
    let airportCode: String
    let referenceCoordinate: CoordinateConfig
    let elevationFeet: Double
    let timeZone: String
    let gates: [AirportGateConfig]

    var profile: AirportProfile? {
        guard let airportTimeZone = TimeZone(identifier: timeZone) else {
            return nil
        }

        return AirportProfile(
            airportCode: airportCode.uppercased(),
            referenceCoordinate: referenceCoordinate.coordinate,
            elevationFeet: elevationFeet,
            airportTimeZone: airportTimeZone,
            gates: gates.map(\.gate),
            taxiGraph: nil
        )
    }
}

private struct AirportGateConfig: Decodable {
    let name: String
    let coordinate: CoordinateConfig
    let terminalName: String?

    var gate: AirportGate {
        AirportGate(name: name, coordinate: coordinate.coordinate, terminalName: terminalName)
    }
}

private struct CoordinateConfig: Decodable {
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension RadarAirport {
    static let bangor = RadarAirport(
        code: "BGR",
        name: "Bangor International Airport",
        city: "Bangor",
        state: "ME",
        latitude: 44.8074,
        longitude: -68.8281
    )

    static let seedAirports: [RadarAirport] = [
        .bangor,
        .init(code: "BOS", name: "Boston Logan International Airport", city: "Boston", state: "MA", latitude: 42.3656, longitude: -71.0096),
        .init(code: "JFK", name: "John F. Kennedy International Airport", city: "New York", state: "NY", latitude: 40.6413, longitude: -73.7781),
        .init(code: "LGA", name: "LaGuardia Airport", city: "New York", state: "NY", latitude: 40.7769, longitude: -73.8740),
        .init(code: "EWR", name: "Newark Liberty International Airport", city: "Newark", state: "NJ", latitude: 40.6895, longitude: -74.1745),
        .init(code: "PHL", name: "Philadelphia International Airport", city: "Philadelphia", state: "PA", latitude: 39.8744, longitude: -75.2424),
        .init(code: "DCA", name: "Ronald Reagan Washington National Airport", city: "Arlington", state: "VA", latitude: 38.8512, longitude: -77.0402),
        .init(code: "IAD", name: "Washington Dulles International Airport", city: "Dulles", state: "VA", latitude: 38.9531, longitude: -77.4565),
        .init(code: "CLT", name: "Charlotte Douglas International Airport", city: "Charlotte", state: "NC", latitude: 35.2140, longitude: -80.9431),
        .init(code: "ATL", name: "Hartsfield-Jackson Atlanta International Airport", city: "Atlanta", state: "GA", latitude: 33.6407, longitude: -84.4277),
        .init(code: "ORD", name: "O'Hare International Airport", city: "Chicago", state: "IL", latitude: 41.9742, longitude: -87.9073),
        .init(code: "DTW", name: "Detroit Metropolitan Wayne County Airport", city: "Detroit", state: "MI", latitude: 42.2162, longitude: -83.3554),
        .init(code: "MSP", name: "Minneapolis-Saint Paul International Airport", city: "Minneapolis", state: "MN", latitude: 44.8848, longitude: -93.2223),
        .init(code: "DFW", name: "Dallas Fort Worth International Airport", city: "Dallas", state: "TX", latitude: 32.8998, longitude: -97.0403),
        .init(code: "DEN", name: "Denver International Airport", city: "Denver", state: "CO", latitude: 39.8561, longitude: -104.6737),
        .init(code: "MIA", name: "Miami International Airport", city: "Miami", state: "FL", latitude: 25.7959, longitude: -80.2870),
        .init(code: "LAX", name: "Los Angeles International Airport", city: "Los Angeles", state: "CA", latitude: 33.9416, longitude: -118.4085),
        .init(code: "SFO", name: "San Francisco International Airport", city: "San Francisco", state: "CA", latitude: 37.6213, longitude: -122.3790),
        .init(code: "SEA", name: "Seattle-Tacoma International Airport", city: "Seattle", state: "WA", latitude: 47.4502, longitude: -122.3088),
        .init(code: "PHX", name: "Phoenix Sky Harbor International Airport", city: "Phoenix", state: "AZ", latitude: 33.4342, longitude: -112.0116),
        .init(code: "LAS", name: "Harry Reid International Airport", city: "Las Vegas", state: "NV", latitude: 36.0840, longitude: -115.1537)
    ]

    static func from(mapItem: MKMapItem) -> RadarAirport? {
        let coordinate = mapItem.placemark.coordinate
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite else {
            return nil
        }

        let name = cleanedName(mapItem.name ?? mapItem.placemark.title ?? "Airport")
        let code = extractedCode(from: [
            mapItem.name,
            mapItem.placemark.title,
            mapItem.placemark.subtitle
        ])

        return RadarAirport(
            code: code,
            name: name,
            city: mapItem.placemark.locality ?? mapItem.placemark.subAdministrativeArea ?? "",
            state: mapItem.placemark.administrativeArea ?? "",
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }

    private static func cleanedName(_ raw: String) -> String {
        raw
            .components(separatedBy: ",")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? raw
    }

    private static func extractedCode(from candidates: [String?]) -> String? {
        let blacklist: Set<String> = ["USA", "THE", "AIR", "INTL", "APT"]
        let regex = try? NSRegularExpression(pattern: "\\b[A-Z0-9]{3,4}\\b")

        for candidate in candidates.compactMap({ $0?.uppercased() }) {
            let nsRange = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
            let matches = regex?.matches(in: candidate, range: nsRange) ?? []

            for match in matches {
                guard let range = Range(match.range, in: candidate) else { continue }
                let token = String(candidate[range])
                if !blacklist.contains(token) {
                    return token
                }
            }
        }

        return nil
    }
}

@MainActor
final class AirportSearchService: ObservableObject {
    @Published var results: [RadarAirport] = []
    @Published var recentAirports: [RadarAirport] = Array(RadarAirport.seedAirports.prefix(6))

    private var searchTask: Task<Void, Never>?
    private let usRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.8283, longitude: -98.5795),
        span: MKCoordinateSpan(latitudeDelta: 33.0, longitudeDelta: 62.0)
    )

    func updateSearch(for query: String) {
        searchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            return
        }

        searchTask = Task { [weak self] in
            guard let self else { return }

            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }

            let matches = await self.searchAirports(matching: trimmed)
            guard !Task.isCancelled else { return }

            self.results = matches
        }
    }

    func select(_ airport: RadarAirport) {
        results = []
        recentAirports = dedupe([airport] + recentAirports).prefixArray(8)
    }

    func clearResults() {
        results = []
    }

    private func searchAirports(matching query: String) async -> [RadarAirport] {
        let normalized = query.uppercased()
        var merged = RadarAirport.seedAirports.filter { $0.searchIndex.contains(normalized) }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.airport])
        request.region = usRegion

        if let response = try? await MKLocalSearch(request: request).start() {
            let remoteAirports = response.mapItems
                .compactMap(RadarAirport.from(mapItem:))
                .filter { $0.searchIndex.contains(normalized) || merged.count < 6 }

            merged.append(contentsOf: remoteAirports)
        }

        return dedupe(merged).prefixArray(8)
    }

    private func dedupe(_ airports: [RadarAirport]) -> [RadarAirport] {
        var seen: Set<String> = []
        var unique: [RadarAirport] = []

        for airport in airports {
            if seen.insert(airport.id).inserted {
                unique.append(airport)
            }
        }

        return unique
    }
}

private extension Array {
    func prefixArray(_ maxLength: Int) -> [Element] {
        Array(prefix(maxLength))
    }
}
