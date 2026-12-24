//
//  RadioCallsigns.swift
//  Airwaytracker
//
//  Planes broadcast the callsign of whoever is really flying them, not the
//  airline on the ticket: Delta 5123 into Bangor is usually "EDV5123"
//  (Endeavor). This lists the callsigns a board flight may be using.
//

import Foundation

enum RadioCallsigns {
    /// Radio codes that may fly a board airline's flights, likeliest first.
    private static let operators: [String: [String]] = [
        "AA": ["PDT", "JIA", "ENY", "RPA", "AAL", "AWI"],
        "PDT": ["PDT", "AAL"],
        "ENY": ["ENY", "AAL"],
        "DL": ["EDV", "RPA", "SKW", "DAL"],
        "UA": ["GJS", "RPA", "UCA", "SKW", "ASH", "UAL"],
        "MX": ["MXY"],
        "G4": ["AAY"],
        // The board code for Allegiant is cut from its name.
        "AL": ["AAY"]
    ]

    /// `boardCode` is FlightRowViewModel.shortAirline.
    static func candidates(boardCode: String, flightNumber: String) -> [String] {
        let number = flightNumber.trimmingCharacters(in: .whitespaces)
        guard !number.isEmpty else { return [] }
        return (operators[boardCode] ?? [boardCode]).map { $0 + number }
    }
}
