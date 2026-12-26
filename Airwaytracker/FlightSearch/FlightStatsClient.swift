//
//  FlightStatsClient.swift
//  Airwaytracker
//
//  Looks up any flight in the world on FlightStats' public flight tracker
//  pages (the same pages the BGR board already reads). No API key needed:
//  every page carries its data as JSON in `__NEXT_DATA__`.
//
//  - flight(carrier:number:date:)  one flight: status, gates, times, plane
//  - route(from:to:date:)          every flight between two airports that day
//  - board(airport:arrivals:date:) an airport's whole arrivals/departures day
//

import CoreLocation
import Foundation

// MARK: - Models

/// One end of a flight (departure or arrival airport) as FlightStats shows it.
struct FlightStatsEndpoint: Hashable {
    let code: String
    let name: String
    let city: String
    let state: String?
    let country: String?
    let gate: String?
    let terminal: String?
    let baggage: String?
    /// "10:44 AM EST", in the airport's own time.
    let scheduledText: String?
    /// "12:02 PM EST".
    let estimatedActualText: String?
    /// "Actual" or "Estimated".
    let estimatedActualTitle: String?

    var cityLine: String {
        [city, state ?? country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var isActual: Bool { estimatedActualTitle?.lowercased() == "actual" }
}

/// A whole flight from a FlightStats flight tracker page.
struct FlightStatsFlight: Identifiable, Hashable {
    let flightId: String?
    let carrierCode: String
    let carrierName: String
    let flightNumber: String
    let operatedBy: String?
    /// "Scheduled", "Departed", "Landed", "Cancelled", "Diverted"…
    let status: String
    /// "On time", "Delayed by 25m"…
    let statusDescription: String
    /// FlightStats' own colour for the status: green, yellow, red, gray.
    let statusColor: String
    let departure: FlightStatsEndpoint
    let arrival: FlightStatsEndpoint
    let scheduledDeparture: Date?
    let estimatedDeparture: Date?
    let scheduledArrival: Date?
    let estimatedArrival: Date?
    let departureDelayMinutes: Int
    let arrivalDelayMinutes: Int
    let equipmentCode: String?
    let equipmentName: String?
    let tailNumber: String?
    let callsign: String?
    /// "Taxiing", "Climbing", "Cruising", "Descending"…
    let phase: String?
    let isLanded: Bool
    let isCanceled: Bool
    let hasDeparted: Bool
    let codeshares: [String]
    let lastPosition: CLLocationCoordinate2D?
    /// Which way it was flying, from its last two positions.
    let lastHeadingDegrees: Double?
    let lastAltitudeFeet: Int?
    let lastUpdatedText: String?
    /// The date it was searched for, used to refresh it.
    let searchDate: Date

    var id: String { flightId ?? "\(carrierCode)\(flightNumber)-\(departure.code)" }
    var title: String { "\(carrierCode) \(flightNumber)" }

    static func == (lhs: FlightStatsFlight, rhs: FlightStatsFlight) -> Bool {
        lhs.id == rhs.id && lhs.status == rhs.status && lhs.estimatedArrival == rhs.estimatedArrival
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// One row of a route or airport list.
struct FlightStatsListing: Identifiable, Hashable {
    let carrierCode: String
    let carrierName: String
    let flightNumber: String
    let operatedBy: String?
    let departureTimeText: String
    let arrivalTimeText: String
    /// The far airport on an airport board; the arrival airport on a route list.
    let otherAirportCode: String?
    let otherAirportCity: String?
    let sortTime: Date?
    let flightId: String?
    let isCodeshare: Bool

    var id: String { "\(carrierCode)\(flightNumber)-\(flightId ?? departureTimeText)" }
    var title: String { "\(carrierCode) \(flightNumber)" }
}

/// What someone typed, turned into a carrier code + number FlightStats knows.
struct FlightNumberQuery: Hashable {
    let carrierCode: String
    let number: String

    var title: String { "\(carrierCode) \(number)" }

    /// Accepts "AA 5026", "aa5026", "AAL5026", "B6 123", "9E 4321".
    init?(_ text: String) {
        let cleaned = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        let pattern = #"^([A-Z0-9]{2}[A-Z]?)(\d{1,5})[A-Z]?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let carrierRange = Range(match.range(at: 1), in: cleaned),
              let numberRange = Range(match.range(at: 2), in: cleaned) else { return nil }
        let carrier = String(cleaned[carrierRange])
        // A 2-character code must have a letter in it ("12" is not an airline).
        guard carrier.contains(where: \.isLetter) else { return nil }
        let digits = String(cleaned[numberRange]).drop { $0 == "0" }
        guard !digits.isEmpty else { return nil }
        self.carrierCode = FlightNumberQuery.marketingCode(for: carrier)
        self.number = String(digits)
    }

    init(carrierCode: String, number: String) {
        self.carrierCode = carrierCode
        self.number = number
    }

    /// A radio callsign like "JIA5026" (PSA flying as American) → AA 5026.
    init?(callsign: String?) {
        guard let callsign = callsign?.trimmingCharacters(in: .whitespaces).uppercased(),
              callsign.count >= 4,
              let prefix = callsign.prefix(3).allSatisfy(\.isLetter) ? String(callsign.prefix(3)) : nil,
              let code = FlightNumberQuery.callsignPrefixes[prefix] else { return nil }
        let digits = callsign.dropFirst(3).prefix { $0.isNumber }.drop { $0 == "0" }
        guard !digits.isEmpty else { return nil }
        self.carrierCode = code
        self.number = String(digits)
    }

    /// Turns 3-letter airline codes people may type into the 2-letter code.
    static func marketingCode(for code: String) -> String {
        guard code.count == 3 else { return code }
        return callsignPrefixes[code] ?? code
    }

    /// Radio callsign prefixes → the airline whose flight number they fly.
    /// Regional airlines (PSA, Piedmont, Envoy, Endeavor…) fly under the
    /// big airline's flight number.
    static let callsignPrefixes: [String: String] = [
        "AAL": "AA", "JIA": "AA", "PDT": "AA", "ENY": "AA",
        "DAL": "DL", "EDV": "DL",
        "UAL": "UA", "ASH": "UA",
        "ASA": "AS", "QXE": "AS",
        "JBU": "B6", "SWA": "WN", "NKS": "NK", "FFT": "F9", "AAY": "G4",
        "MXY": "MX", "SCX": "SY", "HAL": "HA",
        "ACA": "AC", "JZA": "AC", "WJA": "WS", "TSC": "TS", "POE": "PD",
        "BAW": "BA", "VIR": "VS", "DLH": "LH", "AFR": "AF", "KLM": "KL",
        "IBE": "IB", "EIN": "EI", "ICE": "FI", "SAS": "SK", "FIN": "AY",
        "SWR": "LX", "AUA": "OS", "TAP": "TP", "UAE": "EK", "QTR": "QR",
        "ETD": "EY", "THY": "TK", "ANA": "NH", "JAL": "JL", "QFA": "QF",
        "SIA": "SQ", "CPA": "CX", "KAL": "KE", "AMX": "AM", "VOI": "Y4",
        "AVA": "AV", "LAN": "LA", "CMP": "CM", "RYR": "FR", "EZY": "U2"
    ]
}

// MARK: - Client

enum FlightStatsClient {

    enum LookupError: LocalizedError {
        case notFound
        case unreadable
        case network(String)

        var errorDescription: String? {
            switch self {
            case .notFound: return "No flight found for that day."
            case .unreadable: return "Flight data came back in a form the app couldn't read."
            case .network(let message): return "Couldn't reach the flight data service. \(message)"
            }
        }
    }

    /// FlightStats files Breeze under its three-letter code only.
    private static func pageCode(_ carrier: String) -> String { carrier == "MX" ? "MXY" : carrier }

    /// One flight. `date` is the departure day (local to the departure airport).
    static func flight(carrier: String, number: String, date: Date, flightId: String? = nil) async throws -> FlightStatsFlight {
        let parts = dayParts(date)
        var path = "https://www.flightstats.com/v2/flight-tracker/\(pageCode(carrier))/\(number)?year=\(parts.year)&month=\(parts.month)&date=\(parts.day)"
        if let flightId, !flightId.isEmpty { path += "&flightId=\(flightId)" }
        let tracker = try await trackerState(path)
        guard let raw = tracker["flight"] as? [String: Any], !raw.isEmpty,
              let flight = parseFlight(raw, searchDate: date) else {
            throw LookupError.notFound
        }
        return flight
    }

    /// A flight on the Bangor board, read from the right half of an
    /// out-and-back flight number.
    static func bangorFlight(carrier: String, number: String, date: Date, isArrival: Bool) async throws -> BangorFlightDetails {
        let parts = dayParts(date)
        let path = "https://www.flightstats.com/v2/flight-tracker/\(pageCode(carrier))/\(number)?year=\(parts.year)&month=\(parts.month)&date=\(parts.day)"
        var tracker = try await trackerState(path)
        switch BangorFlightDetails.leg(
            in: tracker, isArrival: isArrival, year: parts.year, month: parts.month, day: parts.day
        ) {
        case .shown: break
        case .page(let flightId): tracker = try await trackerState("\(path)&flightId=\(flightId)")
        case .missing: throw LookupError.notFound
        }
        guard let flight = tracker["flight"] as? [String: Any], !flight.isEmpty else { throw LookupError.notFound }
        return BangorFlightDetails(flight: flight)
    }

    /// Every flight from one airport to another that day, all four 6-hour pages.
    static func route(from origin: String, to destination: String, date: Date) async throws -> [FlightStatsListing] {
        let parts = dayParts(date)
        let base = "https://www.flightstats.com/v2/flight-tracker/route/\(origin)/\(destination)/?year=\(parts.year)&month=\(parts.month)&date=\(parts.day)"
        return try await pagedListings(base: base, departureSide: true)
    }

    /// An airport's arrivals or departures for one day.
    static func board(airport: String, arrivals: Bool, date: Date) async throws -> [FlightStatsListing] {
        let parts = dayParts(date)
        let kind = arrivals ? "arrivals" : "departures"
        let base = "https://www.flightstats.com/v2/flight-tracker/\(kind)/\(airport)/?year=\(parts.year)&month=\(parts.month)&date=\(parts.day)"
        return try await pagedListings(base: base, departureSide: !arrivals)
    }

    // MARK: Paging

    private static func pagedListings(base: String, departureSide: Bool) async throws -> [FlightStatsListing] {
        var all: [FlightStatsListing] = []
        var anyPageLoaded = false
        var lastError: Error?

        // FlightStats lists 6 hours per page.
        for hour in [0, 6, 12, 18] {
            do {
                let tracker = try await trackerState("\(base)&hour=\(hour)")
                anyPageLoaded = true
                guard let route = tracker["route"] as? [String: Any],
                      let flights = route["flights"] as? [[String: Any]] else { continue }
                all.append(contentsOf: flights.compactMap { parseListing($0, departureSide: departureSide) })
            } catch {
                lastError = error
            }
        }

        if !anyPageLoaded, let lastError { throw lastError }

        var seen = Set<String>()
        return all
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.sortTime ?? .distantFuture) < ($1.sortTime ?? .distantFuture) }
    }

    // MARK: Fetching

    // The page for phones leaves out the other half of out-and-back flights.
    private static let userAgent = "Mozilla/5.0"

    private static func trackerState(_ urlString: String) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw LookupError.notFound }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let data: Data
        do {
            let fetched = try await URLSession.shared.data(for: request)
            data = fetched.0
        } catch {
            throw LookupError.network(error.localizedDescription)
        }

        guard let html = String(data: data, encoding: .utf8),
              let start = html.range(of: "__NEXT_DATA__ =") else { throw LookupError.unreadable }
        let tail = html[start.upperBound...]
        guard let end = tail.range(of: ";__NEXT_LOADED_PAGES__") ?? tail.range(of: "</script>") else {
            throw LookupError.unreadable
        }
        let jsonText = tail[..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let json = jsonText.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let state = props["initialState"] as? [String: Any],
              let tracker = state["flightTracker"] as? [String: Any] else {
            throw LookupError.unreadable
        }
        return tracker
    }

    // MARK: Parsing

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func utcDate(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return isoFormatter.date(from: text)
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func endpoint(_ raw: [String: Any]?) -> FlightStatsEndpoint? {
        guard let raw, let code = string(raw["fs"]) ?? string(raw["iata"]) else { return nil }
        let times = raw["times"] as? [String: Any]

        func timeText(_ key: String) -> String? {
            guard let item = times?[key] as? [String: Any],
                  let time = string(item["time"]) else { return nil }
            return [time, string(item["ampm"]), string(item["timezone"])].compactMap { $0 }.joined(separator: " ")
        }

        let estimated = times?["estimatedActual"] as? [String: Any]
        return FlightStatsEndpoint(
            code: string(raw["iata"]) ?? code,
            name: string(raw["name"]) ?? code,
            city: string(raw["city"]) ?? "",
            state: string(raw["state"]),
            country: string(raw["country"]),
            gate: string(raw["gate"]),
            terminal: string(raw["terminal"]),
            baggage: string(raw["baggage"]),
            scheduledText: timeText("scheduled"),
            estimatedActualText: timeText("estimatedActual"),
            estimatedActualTitle: string(estimated?["title"])
        )
    }

    static func parseFlight(_ raw: [String: Any], searchDate: Date) -> FlightStatsFlight? {
        let header = raw["resultHeader"] as? [String: Any]
        let ticket = raw["ticketHeader"] as? [String: Any]
        let carrier = (header?["carrier"] ?? ticket?["carrier"]) as? [String: Any]
        guard let carrierCode = string(carrier?["fs"]).map(FlightNumberQuery.marketingCode),
              let number = string(header?["flightNumber"]) ?? string(ticket?["flightNumber"]),
              let departure = endpoint(raw["departureAirport"] as? [String: Any]),
              let arrival = endpoint(raw["arrivalAirport"] as? [String: Any]) else { return nil }

        let schedule = raw["schedule"] as? [String: Any]
        let status = raw["status"] as? [String: Any]
        let delay = status?["delay"] as? [String: Any]
        let note = raw["flightNote"] as? [String: Any]
        let info = raw["additionalFlightInfo"] as? [String: Any]
        let equipment = info?["equipment"] as? [String: Any]
        let positional = raw["positional"] as? [String: Any]
        let track = positional?["flexTrack"] as? [String: Any]
        // FlightStats lists the newest position first.
        let positions = track?["positions"] as? [[String: Any]] ?? []
        let newest = positions.first

        func coordinate(_ raw: [String: Any]) -> CLLocationCoordinate2D? {
            guard let lat = (raw["lat"] as? NSNumber)?.doubleValue,
                  let lon = (raw["lon"] as? NSNumber)?.doubleValue else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        let position = newest.flatMap(coordinate)
        // The next older position that isn't the same spot.
        let earlier = positions.dropFirst().lazy.compactMap(coordinate).first {
            guard let position else { return false }
            return abs($0.latitude - position.latitude) + abs($0.longitude - position.longitude) > 0.005
        }
        var heading: Double?
        if let position, let earlier {
            heading = AircraftHeadingResolver.bearingDegrees(from: earlier, to: position)
        }

        func minutes(_ key: String) -> Int {
            ((delay?[key] as? [String: Any])?["minutes"] as? NSNumber)?.intValue ?? 0
        }

        let codeshares = (raw["codeshares"] as? [[String: Any]] ?? []).compactMap { item -> String? in
            guard let fs = string(item["fs"]), let n = string(item["flightNumber"]) else { return nil }
            return "\(fs) \(n)"
        }

        let statusText = string(status?["status"]) ?? string(header?["status"]) ?? "Scheduled"
        return FlightStatsFlight(
            flightId: string(raw["flightId"]),
            carrierCode: carrierCode,
            carrierName: string(carrier?["name"]) ?? carrierCode,
            flightNumber: number,
            operatedBy: string(raw["operatedBy"]),
            status: statusText,
            statusDescription: string(status?["statusDescription"]) ?? string(header?["statusDescription"]) ?? "",
            statusColor: string(status?["color"]) ?? string(header?["color"]) ?? "gray",
            departure: departure,
            arrival: arrival,
            scheduledDeparture: utcDate(schedule?["scheduledDepartureUTC"]),
            estimatedDeparture: utcDate(schedule?["estimatedActualDepartureUTC"]),
            scheduledArrival: utcDate(schedule?["scheduledArrivalUTC"]),
            estimatedArrival: utcDate(schedule?["estimatedActualArrivalUTC"]),
            departureDelayMinutes: minutes("departure"),
            arrivalDelayMinutes: minutes("arrival"),
            equipmentCode: string(equipment?["iata"]),
            equipmentName: string(equipment?["name"]),
            tailNumber: string(track?["tailNumber"])?.uppercased(),
            callsign: string(track?["callsign"]),
            phase: string(note?["phase"]),
            isLanded: (note?["landed"] as? Bool) ?? (raw["isLanded"] as? Bool) ?? false,
            isCanceled: (note?["canceled"] as? Bool) ?? statusText.lowercased().contains("cancel"),
            hasDeparted: (note?["hasDepartedRunway"] as? Bool) ?? (note?["hasDepartedGate"] as? Bool) ?? false,
            codeshares: codeshares,
            lastPosition: position,
            lastHeadingDegrees: heading,
            lastAltitudeFeet: (newest?["altitudeFt"] as? NSNumber)?.intValue,
            lastUpdatedText: string(status?["lastUpdatedText"]),
            searchDate: searchDate
        )
    }

    private static func parseListing(_ raw: [String: Any], departureSide: Bool) -> FlightStatsListing? {
        guard let carrier = raw["carrier"] as? [String: Any],
              let code = string(carrier["fs"]).map(FlightNumberQuery.marketingCode),
              let number = string(carrier["flightNumber"]) else { return nil }
        let departure = (raw["departureTime"] as? [String: Any]).flatMap { string($0["timeAMPM"]) } ?? ""
        let arrival = (raw["arrivalTime"] as? [String: Any]).flatMap { string($0["timeAMPM"]) } ?? ""
        let airport = raw["airport"] as? [String: Any]

        // "/flight-tracker/AA/5892?year=2026&month=12&date=4&flightId=1423196115"
        var flightId: String?
        if let url = string(raw["url"]), let range = url.range(of: "flightId=") {
            flightId = String(url[range.upperBound...].prefix { $0.isNumber })
        }

        return FlightStatsListing(
            carrierCode: code,
            carrierName: string(carrier["name"]) ?? code,
            flightNumber: number,
            operatedBy: string(raw["operatedBy"]),
            departureTimeText: departure,
            arrivalTimeText: arrival,
            otherAirportCode: string(airport?["fs"]),
            otherAirportCity: string(airport?["city"]),
            sortTime: utcDate(raw["sortTime"]),
            flightId: flightId,
            isCodeshare: (raw["isCodeshare"] as? Bool) ?? false
        )
    }

    // MARK: Dates

    /// Year/month/day of `date` as seen in Eastern time (the app's home), so
    /// "Today" late at night in Bangor still means Bangor's today.
    static func dayParts(_ date: Date) -> (year: Int, month: Int, day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }
}
