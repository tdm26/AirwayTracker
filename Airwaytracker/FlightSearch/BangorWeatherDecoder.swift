//
//  BangorWeatherDecoder.swift
//  Airwaytracker
//
//  Turns the coded aviation weather for BGR into plain English:
//  - the current METAR (already fetched by AirportDelayService)
//  - the TAF forecast, from aviationweather.gov (free, no key)
//  - crosswind and headwind for each end of BGR's runway 15/33
//

import Foundation

// MARK: - Present-weather codes ("-SHRA BR" → "Light rain showers, mist")

enum WeatherCodeDecoder {

    private static let descriptors: [String: String] = [
        "MI": "shallow", "PR": "partial", "BC": "patches of", "DR": "low drifting",
        "BL": "blowing", "SH": "showers", "TS": "thunderstorm", "FZ": "freezing"
    ]

    private static let phenomena: [String: String] = [
        "DZ": "drizzle", "RA": "rain", "SN": "snow", "SG": "snow grains",
        "IC": "ice crystals", "PL": "ice pellets", "GR": "hail", "GS": "small hail",
        "UP": "unknown precipitation", "BR": "mist", "FG": "fog", "FU": "smoke",
        "VA": "volcanic ash", "DU": "dust", "SA": "sand", "HZ": "haze", "PY": "spray",
        "PO": "dust whirls", "SQ": "squalls", "FC": "funnel cloud", "SS": "sandstorm",
        "DS": "duststorm"
    ]

    /// Decodes a whole wxString, one phrase per group.
    static func decode(_ wxString: String?) -> String? {
        guard let wxString else { return nil }
        let phrases = wxString
            .split(separator: " ")
            .compactMap { decodeGroup(String($0)) }
        guard !phrases.isEmpty else { return nil }
        let joined = phrases.joined(separator: ", ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    /// One group like "-SHRA", "+TSRA", "VCSH" or "FZFG".
    static func decodeGroup(_ raw: String) -> String? {
        var code = raw.uppercased()
        if code == "NSW" { return "no significant weather" }

        var intensity = ""
        var nearby = false
        if code.hasPrefix("-") { intensity = "light "; code.removeFirst() }
        else if code.hasPrefix("+") { intensity = "heavy "; code.removeFirst() }
        if code.hasPrefix("VC") { nearby = true; code.removeFirst(2) }

        var descriptorWords: [String] = []
        var phenomenonWords: [String] = []
        var index = code.startIndex
        while index < code.endIndex {
            let end = code.index(index, offsetBy: 2, limitedBy: code.endIndex) ?? code.endIndex
            let pair = String(code[index..<end])
            if let word = descriptors[pair] {
                descriptorWords.append(word)
            } else if let word = phenomena[pair] {
                phenomenonWords.append(word)
            } else {
                return nil   // Not a weather group; skip it.
            }
            index = end
        }

        var phrase: String
        let isShowers = descriptorWords.contains("showers")
        let isStorm = descriptorWords.contains("thunderstorm")
        let others = descriptorWords.filter { $0 != "showers" && $0 != "thunderstorm" }
        let what = phenomenonWords.joined(separator: " and ")

        if isStorm {
            phrase = what.isEmpty ? "thunderstorm" : "thunderstorm with \(intensity)\(what)"
            intensity = ""
        } else if isShowers {
            phrase = what.isEmpty ? "showers" : "\(what) showers"
        } else {
            phrase = what
        }
        if !others.isEmpty { phrase = (others + [phrase]).joined(separator: " ") }
        phrase = intensity + phrase
        if nearby { phrase += " nearby" }
        return phrase.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Shared plain-English pieces

enum PlainWeather {

    static func compass(_ degrees: Int) -> String {
        let points = ["north", "north-northeast", "northeast", "east-northeast",
                      "east", "east-southeast", "southeast", "south-southeast",
                      "south", "south-southwest", "southwest", "west-southwest",
                      "west", "west-northwest", "northwest", "north-northwest"]
        let index = Int((Double(degrees % 360) / 22.5).rounded()) % 16
        return points[index]
    }

    static func wind(direction: Int?, isVariable: Bool, speed: Int?, gust: Int?) -> String? {
        guard let speed else { return nil }
        if speed == 0 { return "Calm wind" }
        var text: String
        if isVariable || direction == nil {
            text = "Wind changing direction, \(speed) knots"
        } else if let direction {
            text = "Wind from the \(compass(direction)) (\(direction)°) at \(speed) knots"
        } else {
            text = "Wind \(speed) knots"
        }
        if let gust { text += ", gusting to \(gust)" }
        return text
    }

    static func visibility(_ raw: String?) -> String? {
        guard let raw else { return nil }
        if raw.hasSuffix("+") { return "Visibility more than \(raw.dropLast()) miles" }
        if raw == "1" { return "Visibility 1 mile" }
        return "Visibility \(raw) miles"
    }

    static func coverWord(_ cover: String) -> String {
        switch cover {
        case "FEW": return "A few clouds"
        case "SCT": return "Scattered clouds"
        case "BKN": return "Broken clouds"
        case "OVC": return "Overcast"
        case "OVX", "VV": return "Sky hidden (fog or snow)"
        case "CLR", "SKC", "NCD", "NSC", "CAVOK": return "Clear skies"
        default: return cover
        }
    }

    static func clouds(_ layers: [CloudLayer]) -> String? {
        guard !layers.isEmpty else { return nil }
        let parts = layers.map { layer -> String in
            let word = coverWord(layer.cover)
            guard let base = layer.baseFeet else { return word }
            return "\(word) at \(base.formatted()) ft"
        }
        return parts.joined(separator: ", then ")
    }

    /// What the FAA flight category means for a passenger or ramp agent.
    static func category(_ category: String?) -> String? {
        switch category?.uppercased() {
        case "VFR": return "VFR: good visibility, normal operations"
        case "MVFR": return "Marginal VFR: lower clouds or haze, usually little effect on airlines"
        case "IFR": return "IFR: low clouds or poor visibility, pilots fly by instruments, some delays possible"
        case "LIFR": return "Low IFR: very low clouds or fog, delays and diversions are possible"
        default: return nil
        }
    }

    static func fahrenheit(_ celsius: Double) -> Int { Int((celsius * 9 / 5 + 32).rounded()) }
}

// MARK: - Decoded METAR

extension METARReport {
    /// The report as a list of short plain-English lines.
    var plainEnglishLines: [String] {
        var lines: [String] = []
        if let wind = PlainWeather.wind(direction: windDirection, isVariable: windIsVariable,
                                        speed: windSpeedKnots, gust: windGustKnots) {
            lines.append(wind)
        }
        if let vis = PlainWeather.visibility(visibility) { lines.append(vis) }
        if let wx = WeatherCodeDecoder.decode(weather) { lines.append(wx) }
        if let clouds = PlainWeather.clouds(clouds) {
            lines.append(clouds)
        } else if weather == nil {
            lines.append("Clear skies")
        }
        if let temp = temperatureC {
            var text = "Temperature \(PlainWeather.fahrenheit(temp))°F (\(Int(temp.rounded()))°C)"
            if let dew = dewpointC { text += ", dew point \(PlainWeather.fahrenheit(dew))°F" }
            lines.append(text)
        }
        if let inHg = altimeterInHg {
            lines.append(String(format: "Pressure %.2f inHg", inHg))
        }
        if let category = PlainWeather.category(flightCategory) { lines.append(category) }
        return lines
    }
}

// MARK: - Runway wind (BGR 15/33)

struct RunwayWind: Identifiable {
    /// "15" or "33".
    let runway: String
    /// Positive is headwind, negative is tailwind.
    let headwindKnots: Int
    let crosswindKnots: Int
    /// "left" or "right", as seen by a pilot on that runway.
    let crosswindFrom: String?
    let gustCrosswindKnots: Int?

    var id: String { runway }

    var headwindText: String {
        if headwindKnots > 0 { return "\(headwindKnots) kt headwind" }
        if headwindKnots < 0 { return "\(-headwindKnots) kt tailwind" }
        return "No headwind"
    }

    var crosswindText: String {
        guard crosswindKnots > 0 else { return "No crosswind" }
        var text = "\(crosswindKnots) kt crosswind"
        if let side = crosswindFrom { text += " from the \(side)" }
        if let gust = gustCrosswindKnots, gust > crosswindKnots { text += ", \(gust) in gusts" }
        return text
    }

    /// Rough guide for the airline jets that use BGR. Real limits depend on
    /// the aircraft and on whether the runway is wet or icy.
    var severity: Severity {
        let worst = max(crosswindKnots, gustCrosswindKnots ?? 0)
        if worst >= 25 { return .strong }
        if worst >= 15 { return .moderate }
        return .light
    }

    enum Severity { case light, moderate, strong }
}

enum BangorRunways {
    /// True headings of BGR runway ends. The painted numbers are magnetic;
    /// METAR wind is true, so compare against true headings.
    static let ends: [(name: String, trueHeading: Double)] = [("15", 135), ("33", 315)]

    static func winds(for metar: METARReport) -> [RunwayWind] {
        guard let speed = metar.windSpeedKnots, speed > 0,
              !metar.windIsVariable, let direction = metar.windDirection else { return [] }
        return ends.map { end in
            let angle = (Double(direction) - end.trueHeading) * .pi / 180
            let head = Double(speed) * cos(angle)
            let cross = Double(speed) * sin(angle)
            let gustCross = metar.windGustKnots.map { Int(abs(Double($0) * sin(angle)).rounded()) }
            let crossRounded = Int(abs(cross).rounded())
            return RunwayWind(
                runway: end.name,
                headwindKnots: Int(head.rounded()),
                crosswindKnots: crossRounded,
                crosswindFrom: crossRounded == 0 ? nil : (cross > 0 ? "right" : "left"),
                gustCrosswindKnots: gustCross
            )
        }
    }

    /// The end with the most headwind, which is the one likely in use.
    static func favored(for metar: METARReport) -> RunwayWind? {
        winds(for: metar).max { $0.headwindKnots < $1.headwindKnots }
    }
}

// MARK: - TAF

struct TAFPeriod: Identifiable {
    let id: Int
    let from: Date?
    let to: Date?
    /// FM, BECMG, TEMPO, PROB or nil for the first period.
    let change: String?
    let probability: Int?
    let windDirection: Int?
    let windIsVariable: Bool
    let windSpeedKnots: Int?
    let windGustKnots: Int?
    let visibility: String?
    let weather: String?
    let clouds: [CloudLayer]

    init(index: Int, json: [String: Any]) {
        func number(_ key: String) -> Double? {
            if let n = json[key] as? NSNumber { return n.doubleValue }
            if let s = json[key] as? String { return Double(s.trimmingCharacters(in: CharacterSet(charactersIn: "+ "))) }
            return nil
        }
        id = index
        from = number("timeFrom").map { Date(timeIntervalSince1970: $0) }
        to = number("timeTo").map { Date(timeIntervalSince1970: $0) }
        let rawChange = (json["fcstChange"] as? String)?.uppercased()
        change = (rawChange?.isEmpty ?? true) ? nil : rawChange
        probability = number("probability").map { Int($0) }
        if let dir = json["wdir"] as? String, dir.uppercased() == "VRB" {
            windDirection = nil
            windIsVariable = true
        } else {
            windDirection = number("wdir").map { Int($0.rounded()) }
            windIsVariable = false
        }
        windSpeedKnots = number("wspd").map { Int($0.rounded()) }
        windGustKnots = number("wgst").map { Int($0.rounded()) }
        if let vis = json["visib"] as? String {
            visibility = vis
        } else if let vis = json["visib"] as? NSNumber {
            let value = vis.doubleValue
            visibility = value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
        } else {
            visibility = nil
        }
        let wx = (json["wxString"] as? String)?.trimmingCharacters(in: .whitespaces)
        weather = (wx?.isEmpty ?? true) ? nil : wx
        clouds = (json["clouds"] as? [[String: Any]] ?? []).compactMap { layer in
            guard let cover = layer["cover"] as? String else { return nil }
            return CloudLayer(cover: cover.uppercased(), baseFeet: (layer["base"] as? NSNumber)?.intValue)
        }
    }

    /// "From 3 PM", "Between 6 PM and 9 PM, at times", "40% chance between…".
    func timeHeading(timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE h a"
        let start = from.map(formatter.string) ?? "?"
        let end = to.map(formatter.string) ?? "?"
        switch change {
        case "FM": return "From \(start)"
        case "BECMG": return "Changing between \(start) and \(end)"
        case "TEMPO": return "At times between \(start) and \(end)"
        case "PROB":
            return "\(probability ?? 30)% chance between \(start) and \(end)"
        default:
            return "\(start) to \(end)"
        }
    }

    /// Plain-English lines for the period. Change groups only list what changes.
    var plainEnglishLines: [String] {
        var lines: [String] = []
        if let wind = PlainWeather.wind(direction: windDirection, isVariable: windIsVariable,
                                        speed: windSpeedKnots, gust: windGustKnots) {
            lines.append(wind)
        }
        if let vis = PlainWeather.visibility(visibility) { lines.append(vis) }
        if let wx = WeatherCodeDecoder.decode(weather) { lines.append(wx) }
        if let clouds = PlainWeather.clouds(clouds) { lines.append(clouds) }
        return lines
    }
}

struct TAFReport {
    let rawText: String?
    let issued: Date?
    let periods: [TAFPeriod]

    init?(json: [String: Any]) {
        guard let forecasts = json["fcsts"] as? [[String: Any]] else { return nil }
        rawText = json["rawTAF"] as? String
        issued = (json["issueTime"] as? String).flatMap(TAFReport.parseDate)
        periods = forecasts.enumerated().map { TAFPeriod(index: $0.offset, json: $0.element) }
    }

    /// "2026-12-04T17:20:00.000Z" or "2026-12-04 17:20:00".
    private static func parseDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        if let date = ISO8601DateFormatter().date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)
    }
}

/// Loads BGR's TAF. TAFs are issued every 6 hours, so a 15-minute cache is plenty.
@MainActor
final class BangorTAFService: ObservableObject {
    static let shared = BangorTAFService()

    @Published private(set) var report: TAFReport?
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?
    private var lastFetched: Date?

    private init() {}

    func refresh(force: Bool = false) async {
        if isLoading { return }
        if !force, let lastFetched, Date().timeIntervalSince(lastFetched) < 15 * 60 { return }
        isLoading = true
        defer { isLoading = false }

        var components = URLComponents(string: "https://aviationweather.gov/api/data/taf")!
        components.queryItems = [
            URLQueryItem(name: "ids", value: "KBGR"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Airwaytracker iOS", forHTTPHeaderField: "User-Agent")

        guard let fetched = try? await URLSession.shared.data(for: request),
              let rows = try? JSONSerialization.jsonObject(with: fetched.0) as? [[String: Any]],
              let first = rows.first,
              let parsed = TAFReport(json: first) else {
            errorText = report == nil
                ? "Couldn't load the forecast. Pull down to try again."
                : "Couldn't refresh the forecast. Showing the last one."
            return
        }
        report = parsed
        lastFetched = Date()
        errorText = nil
    }
}
