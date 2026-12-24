///
//  AircraftFetcher.swift
//  Airwaytrack
//
//  Created by CodeU on 12/6/25.
//

//
//  AircraftFetcher.swift
//  Airwaytrack
//
//  Created by CodeU on 12/6/25.
//

import Foundation
import SwiftUI

final class AircraftFetcher: ObservableObject {

    /// Flight dates are anchored to Bangor (BGR) local time, so date math has to use
    /// that time zone. Using the device calendar sent the wrong day to FlightStats
    /// whenever the phone wasn't on Eastern time.
    private static let airportCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }()

    typealias LookupResult = (type: String?, tail: String?, arrivalGate: String?)

    /// Cache keyed by "AA5416-2025-12-11" → (type, tail, arrivalGate).
    /// Shared by every flight card (each card has its own fetcher), so scrolling the
    /// list or reopening it doesn't scrape FlightStats again for the same flight.
    /// Only touched on the main thread.
    private static var sharedCache: [String: (result: LookupResult, fetchedAt: Date)] = [:]
    /// Callers waiting on a lookup that's already running, so two cards for the
    /// same flight make one request.
    private static var pending: [String: [(String?, String?, String?) -> Void]] = [:]
    /// Tail numbers and gates change during the day (aircraft swaps), so refresh
    /// a cached entry after this long.
    private static let cacheLifetime: TimeInterval = 20 * 60

    /// FlightStats' estimated/actual arrival time per flight, same keys as `sharedCache`.
    /// Only touched on the main thread.
    private static var arrivalEstimates: [String: FlightStatsArrivalEstimate] = [:]

    /// Where and when the flight leaves its origin (gate, pushback/takeoff
    /// times), same keys as `sharedCache`. Only touched on the main thread.
    private static var departureInfos: [String: FlightStatsDepartureInfo] = [:]

    /// FlightStats' origin gate and departure times for a flight, if a lookup has found them.
    static func departureInfo(airline: String, flight: String, date: Date) -> FlightStatsDepartureInfo? {
        guard let key = cacheKey(airline: airline, flight: flight, date: date) else { return nil }
        return departureInfos[key]
    }

    /// FlightStats' latest arrival estimate for a flight, if a lookup has found one.
    static func arrivalEstimate(airline: String, flight: String, date: Date) -> FlightStatsArrivalEstimate? {
        guard let key = cacheKey(airline: airline, flight: flight, date: date) else { return nil }
        return arrivalEstimates[key]
    }

    private static func cacheKey(airline: String, flight: String, date: Date) -> String? {
        let comps = airportCalendar.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return nil }
        return "\(airline)\(flight)-\(year)-\(month)-\(day)"
    }

    var cache: [String: LookupResult] {
        Self.sharedCache.mapValues(\.result)
    }

    // MARK: - Public API

    /// Fetch aircraft type + tail number + arrival gate from FlightStats for a given airline/flight/date.
    func fetchAircraftTypeAndArrivalGate(
        airline: String,
        flight: String,
        date: Date,
        completion: @escaping (String?, String?, String?) -> Void
    ) {
        let cal = Self.airportCalendar
        let comps = cal.dateComponents([.year, .month, .day], from: date)

        guard let year = comps.year,
              let month = comps.month,
              let day = comps.day else {
            completion(nil, nil, nil)
            return
        }

        let cacheKey = "\(airline)\(flight)-\(year)-\(month)-\(day)"

        // 1) Cache hit (fresh enough)
        if let cached = Self.sharedCache[cacheKey],
           Date().timeIntervalSince(cached.fetchedAt) < Self.cacheLifetime {
            completion(cached.result.type, cached.result.tail, cached.result.arrivalGate)
            return
        }

        // 1b) Same lookup already running: wait for it instead of firing another.
        if Self.pending[cacheKey] != nil {
            Self.pending[cacheKey]?.append(completion)
            return
        }
        Self.pending[cacheKey] = [completion]

        // Hand the result to everyone waiting on this key.
        let finish: (String?, String?, String?) -> Void = { type, tail, gate in
            let waiters = Self.pending.removeValue(forKey: cacheKey) ?? []
            for waiter in waiters { waiter(type, tail, gate) }
        }

        // 2) Try date-specific URL first (prevents parsing the wrong day's instance of the flight)
        let urls = buildCandidateURLs(airline: airline, flight: flight, year: year, month: month, day: day)

        fetchFirstWorkingHTML(from: urls) { [weak self] html in
            guard let self = self, let html = html else {
                DispatchQueue.main.async {
                    // Keep serving an older cached answer rather than nothing.
                    if let stale = Self.sharedCache[cacheKey]?.result {
                        finish(stale.type, stale.tail, stale.arrivalGate)
                    } else {
                        finish(nil, nil, nil)
                    }
                }
                return
            }

            let parsed = self.parseFlightInfo(fromHTML: html, targetDate: date)
            let estimate = self.parseArrivalEstimate(fromHTML: html, targetDate: date)
            let departure = self.parseDepartureInfo(fromHTML: html, targetDate: date)
            let normalizedType = AircraftFetcher.normalize(parsed.rawType)
            let tail = parsed.tail?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let arrivalGate = parsed.arrivalGate?.trimmingCharacters(in: .whitespacesAndNewlines)

            DispatchQueue.main.async {
                if let estimate {
                    Self.arrivalEstimates[cacheKey] = estimate
                }
                if let departure {
                    Self.departureInfos[cacheKey] = departure
                }
                if normalizedType != nil || tail != nil || arrivalGate != nil {
                    Self.sharedCache[cacheKey] = ((normalizedType, tail, arrivalGate), Date())
                }
                finish(normalizedType, tail, arrivalGate)
            }
        }
    }

    /// Backward-compatible helper: returns only (type, tail).
    func fetchAircraftType(
        airline: String,
        flight: String,
        date: Date,
        completion: @escaping (String?, String?) -> Void
    ) {
        fetchAircraftTypeAndArrivalGate(airline: airline, flight: flight, date: date) { type, tail, _ in
            completion(type, tail)
        }
    }

    // MARK: - Networking

    private func buildCandidateURLs(airline: String, flight: String, year: Int, month: Int, day: Int) -> [URL] {
        // Base:
        // https://www.flightstats.com/v2/flight-tracker/AA/5026
        //
        // Date variants (FlightStats commonly supports these query params):
        // ?year=2026&month=2&date=2
        //
        // We try a couple formats because FlightStats has changed this in the past.

        var urls: [URL] = []

        let base = "https://www.flightstats.com/v2/flight-tracker/\(airline)/\(flight)"

        // Variant A
        if var c = URLComponents(string: base) {
            c.queryItems = [
                URLQueryItem(name: "year", value: "\(year)"),
                URLQueryItem(name: "month", value: "\(month)"),
                URLQueryItem(name: "date", value: "\(day)")
            ]
            if let u = c.url { urls.append(u) }
        }

        // Variant B (some builds use "day" instead of "date")
        if var c = URLComponents(string: base) {
            c.queryItems = [
                URLQueryItem(name: "year", value: "\(year)"),
                URLQueryItem(name: "month", value: "\(month)"),
                URLQueryItem(name: "day", value: "\(day)")
            ]
            if let u = c.url { urls.append(u) }
        }

        // Final fallback: no date params
        if let u = URL(string: base) { urls.append(u) }

        return urls
    }

    private func fetchFirstWorkingHTML(from urls: [URL], completion: @escaping (String?) -> Void) {
        guard !urls.isEmpty else { completion(nil); return }

        var index = 0

        func tryNext() {
            if index >= urls.count {
                completion(nil)
                return
            }

            let url = urls[index]
            index += 1

            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 20

            // Browser-ish headers
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
            req.setValue("https://www.flightstats.com", forHTTPHeaderField: "Referer")
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                         forHTTPHeaderField: "Accept")
            req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

            URLSession.shared.dataTask(with: req) { data, _, error in
                guard error == nil,
                      let data = data,
                      let html = String(data: data, encoding: .utf8),
                      !html.isEmpty else {
                    tryNext()
                    return
                }

                // Basic sanity: FlightStats pages almost always include __NEXT_DATA__
                if html.range(of: "__NEXT_DATA__", options: .caseInsensitive) == nil {
                    // If this variant returns something odd, try the next URL
                    tryNext()
                    return
                }

                completion(html)
            }.resume()
        }

        tryNext()
    }

    // MARK: - Parsing

    private func parseFlightInfo(fromHTML html: String, targetDate: Date) -> (rawType: String?, tail: String?, arrivalGate: String?) {

        // Preferred: parse the Next.js JSON state
        if let jsonBlock = extractNextDataJSON(from: html),
           let data = jsonBlock.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {

            // FlightStats has used both:
            // props.initialState.FlightTracker
            // props.pageProps.initialState.FlightTracker
            let initialState =
            (root["props"] as? [String: Any])?["initialState"] as? [String: Any]
            ?? ((root["props"] as? [String: Any])?["pageProps"] as? [String: Any])?["initialState"] as? [String: Any]

            if let flightTracker = initialState?["FlightTracker"] as? [String: Any] {

                let flightsArray = (flightTracker["flights"] as? [[String: Any]])
                let singleFlight = (flightTracker["flight"] as? [String: Any])

                // Choose the flight dict that matches target date if possible
                let chosen: [String: Any]? = {
                    if let flights = flightsArray, !flights.isEmpty {
                        // We try to find any string in the flight dict containing "YYYY-MM-DD"
                        let dayKey = isoDayString(from: targetDate)
                        if let match = flights.first(where: { dictContainsISODate($0, dayKey: dayKey) }) {
                            return match
                        }
                        return flights.first
                    }
                    return singleFlight
                }()

                if let chosen = chosen {
                    let rawType = extractEquipment(from: chosen)
                    let tail = (findString(keys: ["tailNumber", "tail", "aircraftTailNumber"], in: chosen))
                    // Read the gate from arrivalAirport first: a search for any "gate"
                    // key could land on departureAirport's and show the origin's gate.
                    let gate = ((chosen["arrivalAirport"] as? [String: Any]).flatMap { Self.nonEmptyString($0["gate"]) })
                        ?? findString(keys: ["arrivalGate", "gateArrival", "arrival_gate"], in: chosen)

                    if rawType != nil || tail != nil || gate != nil {
                        return (rawType, tail, gate)
                    }
                }
            }
        }

        // Fallback: regex directly in HTML
        let namePattern =
        #""equipment"\s*:\s*\{[^}]*"name"\s*:\s*"([^"]+)""#
        let codePattern =
        #""equipment"\s*:\s*\{[^}]*"iata"\s*:\s*"([^"]+)""#
        let descPattern =
        #""equipmentDescription"\s*:\s*"([^"]+)""#
        let code2Pattern =
        #""equipmentCode"\s*:\s*"([^"]+)""#

        let rawType = firstMatch(pattern: namePattern, in: html)
        ?? firstMatch(pattern: codePattern, in: html)
        ?? firstMatch(pattern: descPattern, in: html)
        ?? firstMatch(pattern: code2Pattern, in: html)

        let tail = firstMatch(pattern: #""tailNumber"\s*:\s*"([^"]+)""#, in: html)
        let arrivalGate = firstMatch(pattern: #""arrivalGate"\s*:\s*"([^"]+)""#, in: html)

        return (rawType, tail, arrivalGate)
    }

    /// FlightStats keeps its best arrival time in `schedule.estimatedActualArrivalUTC`,
    /// with `estimatedActualArrivalRunway` saying whether it's a runway or gate time
    /// and `estimatedActualArrivalTitle` saying "Estimated" or "Actual".
    private func parseArrivalEstimate(fromHTML html: String, targetDate: Date) -> FlightStatsArrivalEstimate? {
        // Prefer the flight entry for the right day, so we don't read yesterday's times.
        var text = html
        if let chosen = chosenFlight(fromHTML: html, targetDate: targetDate),
           let chosenData = try? JSONSerialization.data(withJSONObject: chosen),
           let chosenText = String(data: chosenData, encoding: .utf8) {
            text = chosenText
        }

        guard let utc = firstMatch(pattern: #""estimatedActualArrivalUTC"\s*:\s*"([^"]+)""#, in: text),
              let time = Self.parseISODate(utc) else {
            return nil
        }
        let runwayFlag = firstMatch(pattern: #""estimatedActualArrivalRunway"\s*:\s*(true|false)"#, in: text)
        let title = firstMatch(pattern: #""estimatedActualArrivalTitle"\s*:\s*"([^"]+)""#, in: text)

        return FlightStatsArrivalEstimate(
            time: time,
            isRunwayTime: runwayFlag?.lowercased() == "true",
            isActual: title?.lowercased().contains("actual") == true
        )
    }

    /// The FlightTracker entry for the target day from the page's Next.js state.
    private func chosenFlight(fromHTML html: String, targetDate: Date) -> [String: Any]? {
        guard let jsonBlock = extractNextDataJSON(from: html),
              let data = jsonBlock.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let initialState =
        (root["props"] as? [String: Any])?["initialState"] as? [String: Any]
        ?? ((root["props"] as? [String: Any])?["pageProps"] as? [String: Any])?["initialState"] as? [String: Any]
        guard let tracker = initialState?["FlightTracker"] as? [String: Any] else { return nil }
        let dayKey = isoDayString(from: targetDate)
        if let flights = tracker["flights"] as? [[String: Any]], !flights.isEmpty {
            return flights.first(where: { dictContainsISODate($0, dayKey: dayKey) }) ?? flights.first
        }
        return tracker["flight"] as? [String: Any]
    }

    /// Origin airport, gate and departure times. FlightStats keeps the gate in
    /// `departureAirport.gate` and its best departure time in
    /// `schedule.estimatedActualDepartureUTC`, with `...DepartureRunway` saying
    /// whether that's a takeoff (runway) or pushback (gate) time.
    private func parseDepartureInfo(fromHTML html: String, targetDate: Date) -> FlightStatsDepartureInfo? {
        guard let chosen = chosenFlight(fromHTML: html, targetDate: targetDate) else { return nil }
        let airport = chosen["departureAirport"] as? [String: Any]
        let schedule = chosen["schedule"] as? [String: Any]

        let code = airport.flatMap { Self.nonEmptyString($0["iata"]) ?? Self.nonEmptyString($0["fs"]) }
        let city = airport.flatMap { Self.nonEmptyString($0["city"]) }
        let gate = airport.flatMap { Self.nonEmptyString($0["gate"]) }
        let terminal = airport.flatMap { Self.nonEmptyString($0["terminal"]) }
        let scheduled = schedule.flatMap { Self.nonEmptyString($0["scheduledDepartureUTC"]) }.flatMap(Self.parseISODate)
        let best = schedule.flatMap { Self.nonEmptyString($0["estimatedActualDepartureUTC"]) }.flatMap(Self.parseISODate)
        let title = schedule.flatMap { Self.nonEmptyString($0["estimatedActualDepartureTitle"]) }?.lowercased() ?? ""
        let isRunway = (schedule?["estimatedActualDepartureRunway"] as? Bool) ?? false

        guard code != nil || gate != nil || scheduled != nil || best != nil else { return nil }
        return FlightStatsDepartureInfo(
            airportCode: code?.uppercased(),
            airportCity: city,
            gate: gate,
            terminal: terminal,
            scheduledDeparture: scheduled,
            bestDeparture: best,
            isActual: title.contains("actual"),
            isRunwayTime: isRunway
        )
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text != "--", text != "N/A" else { return nil }
        return text
    }

    private static func parseISODate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    private func extractEquipment(from flightDict: [String: Any]) -> String? {
        if let equipment = flightDict["equipment"] as? [String: Any] {
            // Prefer full name then iata
            return (equipment["name"] as? String) ?? (equipment["iata"] as? String)
        }
        // Some states store these separately
        return findString(keys: ["equipmentDescription", "equipmentCode"], in: flightDict)
    }

    // MARK: - Date matching helpers

    private func isoDayString(from date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = Self.airportCalendar.timeZone
        return df.string(from: date)
    }

    private func dictContainsISODate(_ dict: [String: Any], dayKey: String) -> Bool {
        // Search ALL strings inside dict to see if any contain the day string
        return containsString(dayKey, in: dict)
    }

    private func containsString(_ needle: String, in any: Any) -> Bool {
        if let s = any as? String {
            return s.contains(needle)
        } else if let arr = any as? [Any] {
            return arr.contains(where: { containsString(needle, in: $0) })
        } else if let dict = any as? [String: Any] {
            return dict.values.contains(where: { containsString(needle, in: $0) })
        }
        return false
    }

    // MARK: - Recursive lookup

    /// Finds the first String value for any of the given keys anywhere in a nested dict/array structure.
    private func findString(keys: [String], in any: Any) -> String? {
        let keySet = Set(keys.map { $0.lowercased() })
        return findString(keySet: keySet, in: any)
    }

    private func findString(keySet: Set<String>, in any: Any) -> String? {
        if let dict = any as? [String: Any] {
            // Direct key hit
            for (k, v) in dict {
                if keySet.contains(k.lowercased()), let s = v as? String, !s.isEmpty {
                    return s
                }
            }
            // Recurse
            for v in dict.values {
                if let found = findString(keySet: keySet, in: v) { return found }
            }
        } else if let arr = any as? [Any] {
            for v in arr {
                if let found = findString(keySet: keySet, in: v) { return found }
            }
        }
        return nil
    }

    // MARK: - __NEXT_DATA__ extraction + regex helper

    private func extractNextDataJSON(from html: String) -> String? {
        guard let startTagRange = html.range(
            of: "<script id=\"__NEXT_DATA__\" type=\"application/json\">",
            options: [.caseInsensitive]
        ) else {
            return nil
        }

        let jsonStart = startTagRange.upperBound

        guard let endTagRange = html.range(of: "</script>",
                                           options: [],
                                           range: jsonStart..<html.endIndex) else {
            return nil
        }

        let jsonString = String(html[jsonStart..<endTagRange.lowerBound])
        return jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2 else { return nil }
        guard let swiftRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[swiftRange])
    }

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
