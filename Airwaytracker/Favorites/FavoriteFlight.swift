//
//  FavoriteFlight.swift
//  Airwaytracker
//
//  A flight number you starred, e.g. "AA 5891 arriving from Philadelphia".
//  Unlike a tracked flight (one day only), a favorite stays until you remove
//  it, and shows that flight's status every day it's on the Bangor board.
//
//  Stored in Firestore at users/{uid}/favorites/{id}, so it follows your
//  sign-in to every device.
//

import Foundation
import FirebaseFirestore

struct FavoriteFlight: Identifiable, Equatable {
    /// "AA5891-ARR" / "AA5890-DEP"
    let id: String
    var airlineCode: String       // "AA"
    var flightNumber: String      // "5891"
    var airlineName: String       // "American"
    var city: String              // "Philadelphia, PA"
    var isArrival: Bool
    var usualTime: String         // "11:13P", the time it had when you starred it
    var addedAt: Date

    var displayFlightNumber: String { "\(airlineCode) \(flightNumber)" }

    var routeText: String {
        isArrival ? "\(city) → Bangor" : "Bangor → \(city)"
    }

    static func makeID(airlineCode: String, flightNumber: String, isArrival: Bool) -> String {
        "\(airlineCode)\(flightNumber)-\(isArrival ? "ARR" : "DEP")"
    }

    init(flight: Flight) {
        let code = AirlineCodes.short(for: flight.airline)
        self.id = Self.makeID(airlineCode: code, flightNumber: flight.flightNumber, isArrival: flight.isArrival)
        self.airlineCode = code
        self.flightNumber = flight.flightNumber
        self.airlineName = flight.airline
        self.city = flight.city
        self.isArrival = flight.isArrival
        self.usualTime = flight.time
        self.addedAt = Date()
    }

    init?(id: String, data: [String: Any]) {
        guard let flightNumber = data["flightNumber"] as? String else { return nil }
        self.id = id
        self.airlineCode = data["airlineCode"] as? String ?? ""
        self.flightNumber = flightNumber
        self.airlineName = data["airlineName"] as? String ?? ""
        self.city = data["city"] as? String ?? ""
        self.isArrival = data["isArrival"] as? Bool ?? true
        self.usualTime = data["usualTime"] as? String ?? ""
        self.addedAt = (data["addedAt"] as? Timestamp)?.dateValue() ?? Date()
    }

    var firestoreData: [String: Any] {
        [
            "airlineCode": airlineCode,
            "flightNumber": flightNumber,
            "airlineName": airlineName,
            "city": city,
            "isArrival": isArrival,
            "usualTime": usualTime,
            "addedAt": Timestamp(date: addedAt)
        ]
    }

    /// True when a row on the board is this favorite (any day).
    func matches(_ flight: Flight) -> Bool {
        flight.isArrival == isArrival
            && flight.flightNumber == flightNumber
            // Piedmont and Envoy take turns flying American's flights, so compare
            // the airline the flight is sold under.
            && AirlineCodes.marketing(for: AirlineCodes.short(for: flight.airline))
                == AirlineCodes.marketing(for: airlineCode)
    }
}

/// Today's board info for a favorite.
struct FavoriteBoardStatus: Equatable {
    var time: String
    var status: String
    var gate: String?
    var date: Date
    var isCancelled: Bool
}

/// Two-letter codes the app shows next to a flight number. Same mapping the
/// flight cards use (FlightRowViewModel.shortAirline).
enum AirlineCodes {
    static func short(for airline: String) -> String {
        let upper = airline.uppercased()
        if upper.contains("AMERICAN") { return "AA" }
        if upper.contains("PIEDMONT") { return "PDT" }
        if upper.contains("ENVOY")    { return "ENY" }
        if upper.contains("DELTA")    { return "DL" }
        if upper.contains("UNITED")   { return "UA" }
        if upper.contains("BREEZE")   { return "MX" }
        if upper.contains("ALLEGIANT") { return "G4" }
        return String(upper.prefix(2))
    }

    /// The code the flight is sold under. Piedmont and Envoy fly as American,
    /// so "PDT 5891" is "AA 5891" to anyone looking it up.
    static func marketing(for shortCode: String) -> String {
        switch shortCode {
        case "PDT", "ENY": return "AA"
        default: return shortCode
        }
    }
}
