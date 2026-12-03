//
//  BGRRouteNetwork.swift
//  Airwaytracker
//
//  The airports with nonstop service to and from Bangor (BGR), so the map
//  can pin them the way other flight tracking apps do, and so an inbound
//  flight's origin can be found by its city when FlightStats doesn't say.
//
//  Schedules change every season. When a route starts or ends, add or
//  remove its line below; nothing else needs to change.
//

import CoreLocation
import Foundation

struct RouteNetworkAirport: Identifiable, Hashable {
    let code: String
    let name: String
    let city: String
    let state: String
    let latitude: Double
    let longitude: Double
    /// Carriers flying it to/from BGR, for the marker's caption.
    let airlines: [String]
    /// "Summer", "Winter" and so on; nil when it runs all year.
    let season: String?

    var id: String { code }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// The same airport as a radar airport, so tapping its pin moves the
    /// live map there (handy for watching a plane taxi out at the origin).
    var radarAirport: RadarAirport {
        RadarAirport(code: code, name: name, city: city, state: state, latitude: latitude, longitude: longitude)
    }

    var airlineSummary: String {
        let names = airlines.joined(separator: ", ")
        guard let season else { return names }
        return "\(names) · \(season)"
    }
}

enum BGRRouteNetwork {
    static let airports: [RouteNetworkAirport] = [
        .init(code: "DCA", name: "Reagan National", city: "Washington", state: "DC", latitude: 38.8521, longitude: -77.0377, airlines: ["American"], season: nil),
        .init(code: "PHL", name: "Philadelphia Intl", city: "Philadelphia", state: "PA", latitude: 39.8719, longitude: -75.2411, airlines: ["American"], season: nil),
        .init(code: "CLT", name: "Charlotte Douglas", city: "Charlotte", state: "NC", latitude: 35.2144, longitude: -80.9473, airlines: ["American"], season: "Summer"),
        .init(code: "LGA", name: "LaGuardia", city: "New York", state: "NY", latitude: 40.7769, longitude: -73.8740, airlines: ["American", "Delta"], season: nil),
        .init(code: "JFK", name: "John F. Kennedy", city: "New York", state: "NY", latitude: 40.6413, longitude: -73.7781, airlines: ["Delta"], season: nil),
        .init(code: "EWR", name: "Newark Liberty", city: "Newark", state: "NJ", latitude: 40.6895, longitude: -74.1745, airlines: ["United"], season: nil),
        .init(code: "ORD", name: "O'Hare", city: "Chicago", state: "IL", latitude: 41.9742, longitude: -87.9073, airlines: ["American", "United"], season: "Summer"),
        .init(code: "DEN", name: "Denver Intl", city: "Denver", state: "CO", latitude: 39.8561, longitude: -104.6737, airlines: ["United"], season: "Summer"),
        .init(code: "ATL", name: "Hartsfield-Jackson", city: "Atlanta", state: "GA", latitude: 33.6407, longitude: -84.4277, airlines: ["Delta"], season: "Summer"),
        .init(code: "DTW", name: "Detroit Metro", city: "Detroit", state: "MI", latitude: 42.2162, longitude: -83.3554, airlines: ["Delta"], season: "Summer"),
        .init(code: "MCO", name: "Orlando Intl", city: "Orlando", state: "FL", latitude: 28.4312, longitude: -81.3081, airlines: ["Breeze"], season: nil),
        .init(code: "SFB", name: "Orlando Sanford", city: "Sanford", state: "FL", latitude: 28.7776, longitude: -81.2375, airlines: ["Allegiant"], season: "Winter"),
        .init(code: "TPA", name: "Tampa Intl", city: "Tampa", state: "FL", latitude: 27.9755, longitude: -82.5332, airlines: ["Breeze"], season: nil),
        .init(code: "PIE", name: "St. Pete-Clearwater", city: "St. Petersburg", state: "FL", latitude: 27.9102, longitude: -82.6874, airlines: ["Allegiant"], season: nil),
        .init(code: "PGD", name: "Punta Gorda", city: "Punta Gorda", state: "FL", latitude: 26.9202, longitude: -81.9905, airlines: ["Allegiant"], season: "Winter"),
        .init(code: "FLL", name: "Fort Lauderdale", city: "Fort Lauderdale", state: "FL", latitude: 26.0742, longitude: -80.1506, airlines: ["Allegiant"], season: "Winter"),
        .init(code: "RDU", name: "Raleigh-Durham", city: "Raleigh", state: "NC", latitude: 35.8776, longitude: -78.7875, airlines: ["Breeze"], season: "Summer"),
    ]

    static func airport(code: String?) -> RouteNetworkAirport? {
        guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !code.isEmpty else { return nil }
        return airports.first { $0.code == code }
    }

    /// Best guess from the arrivals board's city text ("Washington, DC",
    /// "Philadelphia", "New York-LGA"…). Returns nil when two airports share
    /// the city and the text doesn't say which.
    static func airport(matchingBoardCity text: String, airline: String) -> RouteNetworkAirport? {
        let upper = text.uppercased()
        if let byCode = airports.first(where: { upper.contains($0.code) }) {
            return byCode
        }
        let cityMatches = airports.filter { upper.contains($0.city.uppercased()) }
        if cityMatches.count == 1 { return cityMatches[0] }

        // Same city, more than one airport: keep the one this airline flies.
        let airlineUpper = airline.uppercased()
        let byAirline = cityMatches.filter { airport in
            airport.airlines.contains { airlineUpper.contains($0.uppercased()) }
        }
        return byAirline.count == 1 ? byAirline[0] : nil
    }
}
