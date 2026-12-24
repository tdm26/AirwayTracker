//
//  RouteHistory.swift
//  Airwaytracker
//
//  How Bangor's flights usually run, from a year of US government records that
//  ship inside the app: how often each flight is on time, and how long the
//  taxi out, the flight and the taxi in really take on each route.
//
//  Built by tools/build_route_history.py. Data: US Bureau of Transportation
//  Statistics (public domain), credited in Settings > Data Sources.
//

import Foundation

struct RouteHistory: Decodable {
    struct Record: Decodable, Equatable {
        let flights: Int
        /// Less than 15 minutes late, the government's rule. Cancelled counts as not.
        let onTimePercent: Int
        let cancelledPercent: Int
        /// Minutes late in the middle of the pack; negative is early.
        let typicalDelay: Int?
        // Known for routes only.
        let airMinutes: Int?
        let taxiOutMinutes: Int?
        let taxiInMinutes: Int?
    }

    private struct Direction: Decodable {
        let routes: [String: Record]
        let flights: [String: Record]
    }

    private let arrivals: Direction
    private let departures: Direction

    /// nil when the file is missing, so the app still runs.
    static let shared = load(from: Bundle.main.url(forResource: "RouteHistory", withExtension: "json"))

    static func load(from url: URL?) -> RouteHistory? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RouteHistory.self, from: data)
    }

    /// One flight number, e.g. DL 5151 from JFK. nil when it flew too little.
    func flight(carrier: String, number: String, otherAirport: String, isArrival: Bool) -> Record? {
        let digits = number.filter(\.isNumber).drop { $0 == "0" }
        return (isArrival ? arrivals : departures).flights["\(carrier)\(digits)-\(otherAirport)"]
    }

    /// Every flight on the route, whatever its airline or number.
    func route(otherAirport: String, isArrival: Bool) -> Record? {
        (isArrival ? arrivals : departures).routes[otherAirport]
    }
}
