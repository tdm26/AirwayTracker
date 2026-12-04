//
//  AirportDelayService.swift
//  Airwaytracker
//
//  Airport delay status for BGR and the hubs its flights connect through:
//  - FAA ground stops, ground delay programs, departure/arrival delays and
//    closures, from the FAA's public NAS Status feed (no key needed)
//  - de-icing: the FAA's own de-icing notices when posted, otherwise an
//    estimate from the live weather (freezing temperature + rain/snow/fog)
//  - runway in use at BGR, estimated from the wind (planes take off and
//    land into the wind)
//

import Foundation

struct FAAAirportEvent: Identifiable, Hashable {
    enum Kind: String {
        case groundStop = "Ground stop"
        case groundDelay = "Ground delay"
        case departureDelay = "Departure delays"
        case arrivalDelay = "Arrival delays"
        case closure = "Closure"
        case deicing = "De-icing"
        case other = "Notice"
    }

    let airport: String
    let kind: Kind
    /// "Thunderstorms, until 12:30 pm EST", "16–30 min, increasing"…
    let detail: String

    var id: String { "\(airport)-\(kind.rawValue)-\(detail)" }

    /// Ground stops and closures stop traffic; the rest slow it.
    var isSevere: Bool { kind == .groundStop || kind == .closure }
}

struct AirportStatus: Identifiable {
    let code: String
    let name: String
    let events: [FAAAirportEvent]
    let metar: METARReport?
    /// "Runway 33 (wind 320° at 12 kt)". BGR only.
    let runwayInUse: String?
    /// nil when no de-icing is expected.
    let deicing: String?

    var id: String { code }

    var hasDelays: Bool { !events.isEmpty }

    var headline: String {
        if let severe = events.first(where: \.isSevere) { return severe.kind.rawValue }
        if let first = events.first { return first.kind.rawValue }
        if deicing != nil { return "Normal · de-icing likely" }
        return "No FAA delays"
    }
}

@MainActor
final class AirportDelayService: ObservableObject {
    static let shared = AirportDelayService()

    /// BGR first, then the hubs BGR's flights go to.
    static let airports: [(code: String, name: String)] = [
        ("BGR", "Bangor"),
        ("PHL", "Philadelphia"),
        ("DCA", "Washington National"),
        ("LGA", "New York LaGuardia"),
        ("JFK", "New York JFK"),
        ("EWR", "Newark"),
        ("CLT", "Charlotte"),
        ("ORD", "Chicago O'Hare"),
        ("ATL", "Atlanta"),
        ("DTW", "Detroit")
    ]

    @Published private(set) var statuses: [AirportStatus] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorText: String?
    @Published private(set) var isLoading = false

    private init() {}

    var bangor: AirportStatus? { statuses.first { $0.code == "BGR" } }

    /// Refresh at most every 3 minutes unless forced.
    func refresh(force: Bool = false) async {
        if isLoading { return }
        if !force, let lastUpdated, Date().timeIntervalSince(lastUpdated) < 180 { return }
        isLoading = true
        defer { isLoading = false }

        async let faa = Self.fetchFAAEvents()
        async let weather = Self.fetchMETARs(codes: Self.airports.map(\.code))
        let (events, metars) = await (faa, weather)

        if events == nil && metars.isEmpty {
            errorText = statuses.isEmpty
                ? "Couldn't load airport status. Pull down to try again."
                : "Couldn't refresh. Showing the last status."
            return
        }

        statuses = Self.airports.map { airport -> AirportStatus in
            let metar = metars["K\(airport.code)"]
            let airportEvents = (events ?? []).filter { $0.airport == airport.code }
            let faaDeicing = airportEvents.first { $0.kind == .deicing }
            return AirportStatus(
                code: airport.code,
                name: airport.name,
                events: airportEvents.filter { $0.kind != .deicing },
                metar: metar,
                runwayInUse: airport.code == "BGR" ? metar.flatMap(Self.bangorRunway) : nil,
                deicing: faaDeicing.map { "FAA: \($0.detail)" } ?? metar.flatMap(Self.deicingEstimate)
            )
        }
        lastUpdated = Date()
        errorText = events == nil ? "FAA delay feed didn't answer; weather is current." : nil
    }

    // MARK: Runway from wind (BGR)

    /// BGR has one runway, 15/33. Its true headings are about 135° and 315°
    /// (the painted numbers are magnetic). Aircraft use the end that faces
    /// the wind.
    nonisolated static func bangorRunway(_ metar: METARReport) -> String? {
        guard let speed = metar.windSpeedKnots else { return nil }
        guard speed >= 4, !metar.windIsVariable, let direction = metar.windDirection else {
            return "Light or variable wind, either direction of 15/33"
        }
        let headwind15 = cos(Double(direction - 135) * .pi / 180)
        let runway = headwind15 >= 0 ? "15" : "33"
        var wind = "wind \(direction)° at \(speed) kt"
        if let gust = metar.windGustKnots { wind += " gusting \(gust)" }
        return "Runway \(runway) likely (\(wind))"
    }

    // MARK: De-icing estimate from weather

    /// Planes need de-icing when it's near or below freezing with moisture
    /// in the air: snow, freezing rain, rain, drizzle, ice pellets or fog.
    nonisolated static func deicingEstimate(_ metar: METARReport) -> String? {
        guard let temp = metar.temperatureC else { return nil }
        let weather = (metar.weather ?? "").uppercased()
        let codes = ["SN", "SG", "PL", "GS", "GR", "IC", "FZ", "RA", "DZ", "UP", "BR", "FG"]
        let moisture = codes.contains { weather.contains($0) }
        let frozen = ["SN", "SG", "PL", "FZ", "IC"].contains { weather.contains($0) }

        if frozen && temp <= 3 { return "Likely: \(weather) at \(Int(temp.rounded()))°C" }
        if moisture && temp <= 3 { return "Likely: \(weather) at \(Int(temp.rounded()))°C" }
        // Frost on wings after a clear cold night, mostly early morning.
        if temp <= 0, let dew = metar.dewpointC, temp - dew <= 2 {
            return "Possible (frost): \(Int(temp.rounded()))°C, humid"
        }
        return nil
    }

    // MARK: METARs (aviationweather.gov, several airports in one call)

    nonisolated private static func fetchMETARs(codes: [String]) async -> [String: METARReport] {
        var components = URLComponents(string: "https://aviationweather.gov/api/data/metar")!
        components.queryItems = [
            URLQueryItem(name: "ids", value: codes.map { "K\($0)" }.joined(separator: ",")),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components.url else { return [:] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Airwaytracker iOS", forHTTPHeaderField: "User-Agent")

        guard let fetched = try? await URLSession.shared.data(for: request),
              let rows = try? JSONSerialization.jsonObject(with: fetched.0) as? [[String: Any]] else { return [:] }

        var result: [String: METARReport] = [:]
        for row in rows {
            guard let report = METARReport(json: row) else { continue }
            // Keep the newest report per station.
            if let existing = result[report.station],
               (existing.observedAt ?? .distantPast) >= (report.observedAt ?? .distantPast) { continue }
            result[report.station] = report
        }
        return result
    }

    // MARK: FAA NAS Status

    nonisolated private static func fetchFAAEvents() async -> [FAAAirportEvent]? {
        guard let url = URL(string: "https://nasstatus.faa.gov/api/airport-status-information") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        guard let fetched = try? await URLSession.shared.data(for: request),
              (fetched.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return FAAStatusParser.events(from: fetched.0)
    }
}

// MARK: - FAA XML

/// Reads the FAA airport status XML:
/// <AIRPORT_STATUS_INFORMATION>
///   <Delay_type><Name>Ground Stop Programs</Name>
///     <Ground_Stop_List><Program><ARPT>ATL</ARPT><Reason>…</Reason><End_Time>…</End_Time></Program>…
///   <Delay_type><Name>General Arrival/Departure Delay Info</Name>
///     <Arrival_Departure_Delay_List><Delay><ARPT>…</ARPT><Reason>…</Reason>
///       <Arrival_Departure Type="Departure"><Min>…</Min><Max>…</Max><Trend>…</Trend>…
enum FAAStatusParser {

    final class Node {
        let name: String
        let attributes: [String: String]
        var text = ""
        var children: [Node] = []
        weak var parent: Node?

        init(name: String, attributes: [String: String], parent: Node?) {
            self.name = name
            self.attributes = attributes
            self.parent = parent
        }

        func child(_ name: String) -> Node? { children.first { $0.name == name } }
        func value(_ name: String) -> String? {
            let text = child(name)?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return (text?.isEmpty == false) ? text : nil
        }

        /// Every descendant that has an <ARPT> child: one airport's entry.
        var airportEntries: [Node] {
            var found: [Node] = []
            for child in children {
                if child.child("ARPT") != nil {
                    found.append(child)
                } else {
                    found.append(contentsOf: child.airportEntries)
                }
            }
            return found
        }
    }

    private final class Builder: NSObject, XMLParserDelegate {
        let root: Node
        private var current: Node

        override init() {
            let root = Node(name: "#root", attributes: [:], parent: nil)
            self.root = root
            self.current = root
            super.init()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let node = Node(name: elementName, attributes: attributeDict, parent: current)
            current.children.append(node)
            current = node
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            current.text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            current = current.parent ?? root
        }
    }

    static func events(from data: Data) -> [FAAAirportEvent]? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse() else { return nil }

        var events: [FAAAirportEvent] = []
        func walk(_ node: Node) {
            if node.name == "Delay_type" {
                let typeName = node.value("Name") ?? ""
                for entry in node.airportEntries {
                    events.append(contentsOf: makeEvents(typeName: typeName, entry: entry))
                }
                return
            }
            node.children.forEach(walk)
        }
        walk(builder.root)
        return events
    }

    private static func makeEvents(typeName: String, entry: Node) -> [FAAAirportEvent] {
        guard let airport = entry.value("ARPT")?.uppercased() else { return [] }
        let name = typeName.lowercased()
        let reason = entry.value("Reason").map(cleanReason)

        if name.contains("ice") || name.contains("icing") || (reason ?? "").lowercased().contains("deic") {
            return [FAAAirportEvent(airport: airport, kind: .deicing, detail: reason ?? "De-icing in progress")]
        }

        if name.contains("ground stop") {
            var detail = reason ?? "Ground stop"
            if let end = entry.value("End_Time") { detail += ", until \(end)" }
            return [FAAAirportEvent(airport: airport, kind: .groundStop, detail: detail)]
        }

        if name.contains("ground delay") {
            var parts = [reason].compactMap { $0 }
            if let avg = entry.value("Avg") { parts.append("average \(avg)") }
            if let max = entry.value("Max") { parts.append("up to \(max)") }
            return [FAAAirportEvent(airport: airport, kind: .groundDelay, detail: parts.joined(separator: ", "))]
        }

        if name.contains("closure") {
            guard let raw = entry.value("Reason"), isWholeAirportClosure(raw) else { return [] }
            var parts: [String] = []
            if let start = entry.value("Start") { parts.append("from \(start)") }
            if let reopen = entry.value("Reopen") { parts.append("reopens \(reopen)") }
            let detail = parts.isEmpty ? "Airport closed" : "Airport closed " + parts.joined(separator: ", ")
            return [FAAAirportEvent(airport: airport, kind: .closure, detail: detail)]
        }

        if name.contains("arrival") || name.contains("departure") {
            let directions = entry.children.filter { $0.name == "Arrival_Departure" }
            guard !directions.isEmpty else {
                return [FAAAirportEvent(airport: airport, kind: .departureDelay, detail: reason ?? "Delays")]
            }
            return directions.map { direction in
                let isArrival = (direction.attributes["Type"] ?? "").lowercased().contains("arrival")
                var parts: [String] = []
                if let min = direction.value("Min"), let max = direction.value("Max") {
                    parts.append("\(shortMinutes(min))–\(shortMinutes(max))")
                }
                if let trend = direction.value("Trend") { parts.append(trend.lowercased()) }
                if let reason { parts.append(reason) }
                return FAAAirportEvent(
                    airport: airport,
                    kind: isArrival ? .arrivalDelay : .departureDelay,
                    detail: parts.joined(separator: ", ")
                )
            }
        }

        return [FAAAirportEvent(airport: airport, kind: .other, detail: reason ?? typeName)]
    }

    /// FAA closure notices include many that only close the airport to some
    /// traffic ("CLSD TO NON SKED TRANSIENT GA"); those don't affect airlines.
    private static func isWholeAirportClosure(_ notam: String) -> Bool {
        let text = notam.uppercased()
        guard text.contains("AD AP CLSD") else { return false }
        return !text.contains("CLSD TO ") && !text.contains(" EXC ")
    }

    /// "WX:Thunderstorms" → "Thunderstorms"; "TM Initiatives:MIT:WX" → "Traffic management (weather)".
    private static func cleanReason(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.uppercased().hasPrefix("WX:") { text = String(text.dropFirst(3)) }
        if text.uppercased().hasPrefix("TM INITIATIVES") {
            return text.uppercased().contains("WX") ? "Traffic management (weather)" : "Traffic management"
        }
        if text.lowercased() == "volume" || text.lowercased().hasSuffix(":volume") { return "Heavy traffic" }
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// "31 minutes" → "31m", "1 hour and 5 minutes" → "1h 5m".
    private static func shortMinutes(_ text: String) -> String {
        text
            .replacingOccurrences(of: " and ", with: " ")
            .replacingOccurrences(of: " hours", with: "h")
            .replacingOccurrences(of: " hour", with: "h")
            .replacingOccurrences(of: " minutes", with: "m")
            .replacingOccurrences(of: " minute", with: "m")
    }
}
