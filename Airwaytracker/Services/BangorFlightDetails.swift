//
//  BangorFlightDetails.swift
//  Airwaytracker
//
//  What a FlightStats flight page adds to a flight on the Bangor board: the
//  plane, its gates, its best times, and whether the airline cancelled it.
//
//  Many Bangor flights go out and come back under one number, so a page can
//  open on the wrong half. `leg` finds the half that belongs to the card.
//

import Foundation

struct FlightStatsArrivalEstimate: Equatable {
    let time: Date
    /// True when the time is a runway (touchdown) time, false for a gate time.
    let isRunwayTime: Bool
    /// True when FlightStats says the time is actual, not estimated.
    let isActual: Bool
}

struct FlightStatsDepartureInfo: Equatable {
    let airportCode: String?
    let airportCity: String?
    let gate: String?
    let terminal: String?
    let scheduledDeparture: Date?
    /// FlightStats' best departure time: estimated, or actual once it left.
    let bestDeparture: Date?
    let isActual: Bool
    /// True when `bestDeparture` is a takeoff (runway) time, false for pushback (gate).
    let isRunwayTime: Bool
}

struct BangorFlightDetails: Equatable {
    var equipment: String?
    var tailNumber: String?
    var arrivalGate: String?
    var arrival: FlightStatsArrivalEstimate?
    var departure: FlightStatsDepartureInfo?
    var isCancelled = false

    enum Leg: Equatable {
        /// The page already shows the right half.
        case shown
        /// The right half is on its own page, with this flight ID.
        case page(flightId: String)
        case missing
    }

    /// Which half of the flight a page is about. `tracker` is the page's
    /// `flightTracker` object.
    static func leg(in tracker: [String: Any], isArrival: Bool, year: Int, month: Int, day: Int) -> Leg {
        if let shown = tracker["flight"] as? [String: Any], isBangorLeg(shown, isArrival: isArrival) {
            return .shown
        }
        // "/flight-tracker/DL/5151?year=2026&month=12&date=26&flightId=1427040591"
        let wanted = ["year": "\(year)", "month": "\(month)", "date": "\(day)"]
        for group in tracker["otherDays"] as? [[String: Any]] ?? [] {
            for flight in group["flights"] as? [[String: Any]] ?? [] where isBangorLeg(flight, isArrival: isArrival) {
                guard let link = flight["url"] as? String,
                      let items = URLComponents(string: link)?.queryItems else { continue }
                let values = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
                if wanted.allSatisfy({ values[$0.key] == $0.value }), let flightId = values["flightId"] {
                    return .page(flightId: flightId)
                }
            }
        }
        return .missing
    }

    private static func isBangorLeg(_ flight: [String: Any], isArrival: Bool) -> Bool {
        let airport = flight[isArrival ? "arrivalAirport" : "departureAirport"] as? [String: Any]
        return (text(airport?["iata"]) ?? text(airport?["fs"])) == "BGR"
    }

    /// Reads the page's `flight` object.
    init(flight: [String: Any]) {
        let info = flight["additionalFlightInfo"] as? [String: Any]
        let plane = info?["equipment"] as? [String: Any]
        equipment = Self.text(plane?["name"]) ?? Self.text(plane?["iata"])

        let positional = flight["positional"] as? [String: Any]
        let track = positional?["flexTrack"] as? [String: Any]
        tailNumber = Self.text(track?["tailNumber"])?.uppercased()

        let note = flight["flightNote"] as? [String: Any]
        let status = flight["status"] as? [String: Any]
        isCancelled = note?["canceled"] as? Bool ?? (Self.text(status?["statusCode"]) == "C")

        let origin = flight["departureAirport"] as? [String: Any]
        let destination = flight["arrivalAirport"] as? [String: Any]
        let schedule = flight["schedule"] as? [String: Any]
        arrivalGate = Self.text(destination?["gate"])

        if !isCancelled, let time = Self.date(schedule?["estimatedActualArrivalUTC"]) {
            arrival = FlightStatsArrivalEstimate(
                time: time,
                isRunwayTime: schedule?["estimatedActualArrivalRunway"] as? Bool ?? false,
                isActual: Self.text(schedule?["estimatedActualArrivalTitle"])?.lowercased() == "actual"
            )
        }

        departure = FlightStatsDepartureInfo(
            airportCode: (Self.text(origin?["iata"]) ?? Self.text(origin?["fs"]))?.uppercased(),
            airportCity: Self.text(origin?["city"]),
            gate: Self.text(origin?["gate"]),
            terminal: Self.text(origin?["terminal"]),
            scheduledDeparture: Self.date(schedule?["scheduledDepartureUTC"]),
            bestDeparture: Self.date(schedule?["estimatedActualDepartureUTC"]),
            isActual: Self.text(schedule?["estimatedActualDepartureTitle"])?.lowercased() == "actual",
            isRunwayTime: schedule?["estimatedActualDepartureRunway"] as? Bool ?? false
        )
    }

    private static func text(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text != "--", text != "N/A" else { return nil }
        return text
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}

/// Flights whose own page says the airline cancelled them. Any thread may ask.
final class AirlineCancellations: @unchecked Sendable {
    static let shared = AirlineCancellations()

    private let lock = NSLock()
    private var keys: Set<String> = []

    func set(_ isCancelled: Bool, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        if isCancelled { keys.insert(key) } else { keys.remove(key) }
    }

    func contains(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return keys.contains(key)
    }
}
