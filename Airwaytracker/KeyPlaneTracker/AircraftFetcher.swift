//
//  AircraftFetcher.swift
//  Airwaytrack
//
//  Created by CodeU on 12/6/25.
//
//  Looks up a board flight on FlightStats once for every card that shows it.
//

import Foundation

@MainActor
enum BangorFlightLookup {
    private static var found: [String: (details: BangorFlightDetails, fetchedAt: Date)] = [:]
    private static var failedAt: [String: Date] = [:]
    /// Lookups already running, so two cards for one flight make one request.
    private static var running: [String: Task<BangorFlightDetails?, Never>] = [:]

    /// Planes, gates and times change during the day, so look again after this.
    static let lifetime: TimeInterval = 20 * 60
    static let retryAfter: TimeInterval = 3 * 60

    /// Arrivals and departures are kept apart: many share one flight number.
    nonisolated static func key(airline: String, number: String, date: Date, isArrival: Bool) -> String {
        let day = FlightStatsClient.dayParts(date)
        return "\(airline)\(number)-\(day.year)-\(day.month)-\(day.day)-\(isArrival ? "in" : "out")"
    }

    static func details(airline: String, number: String, date: Date, isArrival: Bool) async -> BangorFlightDetails? {
        let key = Self.key(airline: airline, number: number, date: date, isArrival: isArrival)
        if let saved = found[key], Date().timeIntervalSince(saved.fetchedAt) < lifetime { return saved.details }
        if let failed = failedAt[key], Date().timeIntervalSince(failed) < retryAfter { return found[key]?.details }
        if let task = running[key] { return await task.value }

        let task = Task {
            try? await FlightStatsClient.bangorFlight(
                carrier: airline, number: number, date: date, isArrival: isArrival
            )
        }
        running[key] = task
        let details = await task.value
        running[key] = nil
        if let details {
            found[key] = (details, Date())
            AirlineCancellations.shared.set(details.isCancelled, for: key)
            failedAt[key] = nil
        } else {
            failedAt[key] = Date()
        }
        // An older answer beats none.
        return details ?? found[key]?.details
    }
}

enum AircraftFetcher {

    // MARK: - Type normalization

    /// Turn equipment strings from scrapes or free ADS-B feeds into canonical type codes.
    static func normalize(_ raw: String?) -> String? {
        guard var up = raw?.uppercased(), !up.isEmpty else { return nil }

        up = up.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "/", with: " ")

        while up.contains("  ") { up = up.replacingOccurrences(of: "  ", with: " ") }
        up = up.trimmingCharacters(in: .whitespacesAndNewlines)

        let compact = up.replacingOccurrences(of: " ", with: "")

        let aliases: [(String, String)] = [
            // The codes planes and schedules really use (ICAO, then IATA).
            ("E75L", "E175"), ("E75S", "E175"), ("E7W", "E175"), ("E75", "E175"),
            ("E70", "E170"), ("E45X", "E145"), ("ER4", "E145"), ("ERD", "E145"),
            ("CRJ7", "CRJ700"), ("CR7", "CRJ700"), ("CRJ9", "CRJ900"), ("CR9", "CRJ900"),
            ("CR5", "CRJ550"), ("CRJ5", "CRJ550"),
            ("319", "A319"), ("320", "A320"), ("32A", "A320"), ("32N", "A320"),
            ("321", "A321"), ("32B", "A321"), ("32Q", "A321"),
            ("221", "A220"), ("223", "A220"),
            ("73G", "B737"), ("73W", "B737"), ("738", "B738"), ("73H", "B738"), ("7M9", "B39M"),
            ("A319", "A319"),
            ("A319100", "A319"),
            ("A320", "A320"),
            ("A320200", "A320"),
            ("A20N", "A320"),
            ("A321", "A321"),
            ("A321200", "A321"),
            ("A21N", "A321"),
            ("A220", "A220"),
            ("BCS1", "A220"),
            ("BCS3", "A220"),
            ("B737", "B737"),
            ("737", "B737"),
            ("B737700", "B737"),
            ("B737800", "B738"),
            ("737800", "B738"),
            ("B738", "B738"),
            ("B39M", "B39M"),
            ("737MAX9", "B39M"),
            ("7379", "B39M"),
            ("E170", "E170"),
            ("E175", "E175"),
            ("E190", "E190"),
            ("E195", "E195"),
            ("CRJ550", "CRJ550"),
            ("CRJ700", "CRJ700"),
            ("CRJ900", "CRJ900"),
            ("AT76", "AT76"),
            ("DH8D", "DH8D")
        ]

        if let direct = aliases.first(where: { compact == $0.0 })?.1 {
            return direct
        }

        if up == "CR9" ||
            up.contains(" CR9") || up.contains("CR9 ") ||
            up.contains("CRJ-900") || up.contains("CRJ 900") || up.contains("CRJ900") ||
            up.contains("RJ 900") || up.contains("RJ900") ||
            up.contains("REGIONAL JET 900") {
            return "CRJ900"
        }

        if up == "CR7" ||
            up.contains(" CR7") || up.contains("CR7 ") ||
            up.contains("CRJ-700") || up.contains("CRJ 700") || up.contains("CRJ700") ||
            up.contains("RJ 700") || up.contains("RJ700") ||
            up.contains("REGIONAL JET 700") {
            return "CRJ700"
        }

        if up == "E145" || up == "E45" ||
            up.contains(" E145") || up.contains("E145 ") ||
            up.contains("E 145") || up.contains("E-145") ||
            up.contains("ERJ145") || up.contains("ERJ 145") ||
            up.contains("EMB-145") || up.contains("EMB 145") ||
            up.contains("EMBRAER RJ145") || up.contains("RJ145") ||
            up.contains("REGIONAL JET 145") {
            return "E145"
        }

        if up == "E175" || up == "E75" ||
            up.contains(" E175") || up.contains("E175 ") ||
            up.contains("E 175") || up.contains("E-175") ||
            up.contains("ERJ175") || up.contains("ERJ 175") ||
            up.contains("EMB-175") || up.contains("EMB 175") ||
            up.contains("EMBRAER 175") ||
            up.contains("REGIONAL JET 175") {
            return "E175"
        }

        if compact.contains("A319") { return "A319" }
        if compact.contains("A320") || compact.contains("A20N") { return "A320" }
        if compact.contains("A321") || compact.contains("A21N") { return "A321" }
        if compact.contains("A220") || compact.contains("BCS1") || compact.contains("BCS3") { return "A220" }
        if compact.contains("737800") || compact.contains("B738") { return "B738" }
        if compact.contains("737MAX9") || compact.contains("B39M") { return "B39M" }
        if compact.contains("737") { return "B737" }
        if compact.contains("E170") { return "E170" }
        if compact.contains("E190") { return "E190" }
        if compact.contains("E195") { return "E195" }
        if compact.contains("CRJ550") { return "CRJ550" }
        if compact.contains("AT76") || compact.contains("ATR72") { return "AT76" }
        if compact.contains("DH8D") || compact.contains("Q400") { return "DH8D" }

        let known = ["A220", "A319", "A320", "A321", "B737", "B738", "B39M", "E145", "E170", "E175", "E190", "E195", "CRJ550", "CRJ700", "CRJ900", "AT76", "DH8D"]
        if known.contains(up) { return up }

        return nil
    }
}
