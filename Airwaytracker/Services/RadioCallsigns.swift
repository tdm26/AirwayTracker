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

/// Republic and SkyWest fly for American, Delta and United alike, so their
/// callsigns don't say whose colors the plane wears. The flight board does:
/// when it lists American 4412, "RPA4412" is painted for American.
final class RegionalPartners: @unchecked Sendable {
    static let shared = RegionalPartners()

    private static let regionals: Set<String> = ["RPA", "SKW", "AWI", "ASH"]
    private static let painted = ["AA": "AAL", "DL": "DAL", "UA": "UAL"]

    private let lock = NSLock()
    private var airlines: [String: String] = [:]

    /// Every flight on the board, arrivals and departures together.
    func update(board: [(boardCode: String, flightNumber: String)]) {
        var found: [String: Set<String>] = [:]
        for flight in board {
            guard let airline = Self.painted[flight.boardCode] else { continue }
            for callsign in RadioCallsigns.candidates(boardCode: flight.boardCode, flightNumber: flight.flightNumber)
            where Self.regionals.contains(String(callsign.prefix(3))) {
                found[callsign, default: []].insert(airline)
            }
        }
        // Two airlines using the same number: better gray than wrong.
        let sure = found.compactMapValues { $0.count == 1 ? $0.first : nil }
        lock.withLock { airlines = sure }
    }

    /// Radio code of the airline a regional flight is painted for, like "AAL".
    func airline(callsign: String?) -> String? {
        guard let callsign else { return nil }
        let key = callsign.uppercased().filter { !$0.isWhitespace }
        return lock.withLock { airlines[key] }
    }
}
