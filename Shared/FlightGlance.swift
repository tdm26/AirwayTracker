//
//  FlightGlance.swift
//  Airwaytracker (iPhone) + AirwaytrackerWatch
//
//  A small, Firebase-free summary of a flight. The iPhone builds these from
//  your tracked flights, your friends' flights and your favorites, then hands
//  them to the Apple Watch app and to CarPlay. This file is compiled into both
//  the iPhone app and the Watch app, so keep it to Foundation only.
//

import Foundation

struct FlightGlance: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case tracking   // you're tracking it (any of your devices)
        case friend     // someone you follow is tracking it
        case favorite   // a flight you starred
    }

    /// How the status should be colored.
    enum Tone: String, Codable {
        case normal, good, warning, bad
    }

    let id: String
    var kind: Kind
    var flightLabel: String          // "AA 5891"
    var route: String                // "PHL → BGR"
    var city: String                 // "Philadelphia, PA"
    var isArrival: Bool
    var scheduledTime: String        // "11:13P" as on the board
    var status: String               // "ON TIME", "Landing in 12m", ...
    var progress: Double             // 0...1
    var eta: Date?
    var gate: String?
    var aircraftType: String?
    var tailNumber: String?
    var ownerName: String?           // for friends' flights
    var updatedAt: Date

    var tone: Tone {
        let s = status.uppercased()
        if s.contains("CANCEL") || s.contains("DIVERT") { return .bad }
        if s.contains("DELAY") || s.contains("STALE") { return .warning }
        if s.contains("LANDED") || s.contains("ARRIVED") || s.contains("DEPARTED") || s.contains("AT GATE") { return .good }
        return .normal
    }

    /// "Arrival" / "Departure"
    var directionText: String { isArrival ? "Arrival" : "Departure" }
}

struct FlightGlanceSnapshot: Codable, Equatable {
    var flights: [FlightGlance]
    var generatedAt: Date

    static let empty = FlightGlanceSnapshot(flights: [], generatedAt: .distantPast)

    /// Key used in the WatchConnectivity application context and in UserDefaults.
    static let storageKey = "flightGlanceSnapshot.v1"

    var tracking: [FlightGlance] { flights.filter { $0.kind == .tracking } }
    var friends: [FlightGlance] { flights.filter { $0.kind == .friend } }
    var favorites: [FlightGlance] { flights.filter { $0.kind == .favorite } }

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    static func decode(_ data: Data?) -> FlightGlanceSnapshot? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(FlightGlanceSnapshot.self, from: data)
    }
}
