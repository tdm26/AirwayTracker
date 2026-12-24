//
//  RampWeatherLogic.swift
//  Airwaytracker
//
//  What the weather means for people working outside on the ramp: wind chill,
//  heat, lightning, strong wind, ice and low visibility, now and over a shift.
//  Pure calculations, no network and no UI, so LogicTests can check them on
//  any computer (see LogicTests/README.md). Foundation only.
//

import Foundation

// MARK: - Advisories

struct RampAdvisory: Identifiable, Equatable {
    enum Kind: String { case lightning, cold, heat, wind, ice, visibility }
    /// Ordered: the higher, the more urgent.
    enum Level: Int, Comparable {
        case note, caution, danger
        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let kind: Kind
    let level: Level
    /// "Wind chill -24°F"
    let title: String
    /// What to do about it, one or two short sentences.
    let detail: String

    var id: String { kind.rawValue }

    var symbolName: String {
        switch kind {
        case .lightning: return "cloud.bolt.fill"
        case .cold: return "thermometer.snowflake"
        case .heat: return "thermometer.sun.fill"
        case .wind: return "wind"
        case .ice: return "snowflake"
        case .visibility: return "eye.slash.fill"
        }
    }
}

/// The few numbers the advisories need, from a METAR or a forecast hour.
struct RampWeatherInput: Equatable {
    var temperatureF: Double?
    var dewpointF: Double?
    var windMph: Double?
    var gustMph: Double?
    /// Statute miles.
    var visibilityMiles: Double?
    /// METAR present-weather codes, e.g. "-SN BR" or "VCTS".
    var weatherCodes: String?
}

enum RampWeatherLogic {

    /// Wind chill in °F (National Weather Service formula). Only defined at or
    /// below 50°F with at least 3 mph of wind; otherwise nil.
    static func windChillF(temperatureF t: Double, windMph v: Double) -> Double? {
        guard t <= 50, v >= 3 else { return nil }
        let factor = pow(v, 0.16)
        return 35.74 + 0.6215 * t - 35.75 * factor + 0.4275 * t * factor
    }

    /// Heat index in °F (NWS Rothfusz regression). Only from 80°F up.
    static func heatIndexF(temperatureF t: Double, dewpointF td: Double) -> Double? {
        guard t >= 80 else { return nil }
        let tc = (t - 32) * 5 / 9
        let dc = (td - 32) * 5 / 9
        let ratio = exp(17.625 * dc / (243.04 + dc)) / exp(17.625 * tc / (243.04 + tc))
        let rh = min(max(100 * ratio, 0), 100)
        let index = -42.379 + 2.04901523 * t + 10.14333127 * rh
            - 0.22475541 * t * rh - 0.00683783 * t * t
            - 0.05481717 * rh * rh + 0.00122874 * t * t * rh
            + 0.00085282 * t * rh * rh - 0.00000199 * t * t * rh * rh
        return max(index, t)
    }

    /// METAR visibility text in miles: "10+", "3", "1/2", "1 1/2", "M1/4".
    static func visibilityMiles(_ text: String?) -> Double? {
        guard let text else { return nil }
        let cleaned = text.uppercased()
            .replacingOccurrences(of: "SM", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "MP+ "))
        var total = 0.0
        var found = false
        for part in cleaned.split(separator: " ") {
            let pieces = part.split(separator: "/").compactMap { Double($0) }
            if pieces.count == 2, pieces[1] != 0 {
                total += pieces[0] / pieces[1]
                found = true
            } else if pieces.count == 1 {
                total += pieces[0]
                found = true
            } else {
                return nil
            }
        }
        return found ? total : nil
    }

    /// Everything worth saying about this weather, most urgent first.
    static func advisories(for input: RampWeatherInput) -> [RampAdvisory] {
        var result: [RampAdvisory] = []
        let groups = (input.weatherCodes ?? "").uppercased().split(separator: " ").map(String.init)

        // Lightning
        let storms = groups.filter { $0.contains("TS") }
        if !storms.isEmpty {
            let atField = storms.contains { !$0.contains("VC") }
            result.append(RampAdvisory(
                kind: .lightning, level: .danger,
                title: atField ? "Thunderstorm at the airport" : "Thunderstorm nearby",
                detail: "Follow your station's ramp closure. Stay off the ramp until your lead gives the all clear."
            ))
        }

        // Ice and frost
        if groups.contains(where: { $0.contains("FZRA") || $0.contains("FZDZ") }) {
            result.append(RampAdvisory(
                kind: .ice, level: .danger,
                title: "Freezing rain",
                detail: "Expect ice on the ramp, stairs and equipment. Drive slowly and plan for de-icing."
            ))
        } else if groups.contains(where: { $0.contains("SN") || $0.contains("PL") || $0.contains("SG") }) {
            result.append(RampAdvisory(
                kind: .ice, level: .caution,
                title: "Snow or ice falling",
                detail: "Plan extra time for de-icing. Watch for slick spots around the gate."
            ))
        } else if let t = input.temperatureF, let td = input.dewpointF, t <= 34, t - td <= 4 {
            result.append(RampAdvisory(
                kind: .ice, level: .note,
                title: "Frost likely",
                detail: "Cold and damp enough for frost on wings and slick spots on the ramp."
            ))
        }

        // Cold
        if let t = input.temperatureF {
            let feels = windChillF(temperatureF: t, windMph: input.windMph ?? 0) ?? t
            let shown = Int(feels.rounded())
            if t <= 50, feels <= -19 {
                // NWS: exposed skin can freeze in 30 minutes at -19°F wind chill.
                result.append(RampAdvisory(
                    kind: .cold, level: .danger,
                    title: "Wind chill \(shown)°F",
                    detail: "Bare skin can freeze in 30 minutes or less. Cover up fully and take warm-up breaks inside."
                ))
            } else if feels <= 0 {
                result.append(RampAdvisory(
                    kind: .cold, level: .caution,
                    title: "Wind chill \(shown)°F",
                    detail: "Cover your face, ears and hands. Swap wet gloves for dry ones and warm up between turns."
                ))
            } else if feels <= 20 {
                result.append(RampAdvisory(
                    kind: .cold, level: .note,
                    title: "Feels like \(shown)°F",
                    detail: "Dress in layers and keep a dry pair of gloves handy."
                ))
            }

            // Heat (OSHA's heat index bands: 91°F moderate, 103°F high)
            if let td = input.dewpointF, let heat = heatIndexF(temperatureF: t, dewpointF: td) {
                let hot = Int(heat.rounded())
                if heat >= 103 {
                    result.append(RampAdvisory(
                        kind: .heat, level: .danger,
                        title: "Heat index \(hot)°F",
                        detail: "High risk of heat illness. Drink water every 15 to 20 minutes and rest in the shade."
                    ))
                } else if heat >= 91 {
                    result.append(RampAdvisory(
                        kind: .heat, level: .caution,
                        title: "Heat index \(hot)°F",
                        detail: "Drink water often and take breaks in the shade. Watch out for each other."
                    ))
                }
            }
        }

        // Wind
        let strongest = max(input.windMph ?? 0, input.gustMph ?? 0)
        if strongest >= 25 {
            result.append(RampAdvisory(
                kind: .wind, level: strongest >= 40 ? .danger : .caution,
                title: "\((input.gustMph ?? 0) > (input.windMph ?? 0) ? "Gusts" : "Wind") to \(Int(strongest.rounded())) mph",
                detail: strongest >= 40
                    ? "Check your station's limits for loaders, stairs and lifts. Secure all equipment and chock carts."
                    : "Set brakes, chock carts and secure anything loose. Hold on to cargo and cabin doors."
            ))
        }

        // Visibility
        if let miles = input.visibilityMiles, miles < 1 {
            result.append(RampAdvisory(
                kind: .visibility, level: miles < 0.5 ? .caution : .note,
                title: "Low visibility",
                detail: "Wear your vest, use wands and lights, and expect slower taxi times."
            ))
        }

        // Stable: equal levels keep the order above.
        return result.enumerated()
            .sorted { ($1.element.level, $0.offset) < ($0.element.level, $1.offset) }
            .map(\.element)
    }
}

// MARK: - Hourly forecast (National Weather Service)

struct RampForecastHour: Equatable {
    let start: Date
    let end: Date
    let temperatureF: Double
    let windMph: Double
    /// Percent, 0 when the forecast doesn't say.
    let precipitationChance: Int
    /// "Chance Snow Showers"
    let summary: String

    var feelsLikeF: Double {
        RampWeatherLogic.windChillF(temperatureF: temperatureF, windMph: windMph) ?? temperatureF
    }
}

/// The weather over a shift, boiled down to what matters.
struct RampShiftOutlook: Equatable {
    let coldest: RampForecastHour
    let warmest: RampForecastHour
    let windiest: RampForecastHour
    /// First hour with at least a 50% chance of rain or snow.
    let firstWet: RampForecastHour?
    /// Any hour that mentions thunder.
    let firstThunder: RampForecastHour?

    /// Nil when the forecast doesn't cover any of `window`.
    init?(hours: [RampForecastHour], window: DateInterval) {
        let covered = hours
            .filter { $0.end > window.start && $0.start < window.end }
            .sorted { $0.start < $1.start }
        guard let coldest = covered.min(by: { $0.feelsLikeF < $1.feelsLikeF }),
              let warmest = covered.max(by: { $0.temperatureF < $1.temperatureF }),
              let windiest = covered.max(by: { $0.windMph < $1.windMph }) else { return nil }
        self.coldest = coldest
        self.warmest = warmest
        self.windiest = windiest
        firstWet = covered.first { $0.precipitationChance >= 50 }
        firstThunder = covered.first { $0.summary.lowercased().contains("thunder") }
    }
}

enum NWSParser {
    /// api.weather.gov ".../forecast/hourly"
    static func hours(from data: Data) -> [RampForecastHour] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let properties = root["properties"] as? [String: Any],
              let periods = properties["periods"] as? [[String: Any]] else { return [] }
        let formatter = ISO8601DateFormatter()
        return periods.compactMap { period in
            guard let start = (period["startTime"] as? String).flatMap(formatter.date),
                  let end = (period["endTime"] as? String).flatMap(formatter.date),
                  let temperature = (period["temperature"] as? NSNumber)?.doubleValue else { return nil }
            let isCelsius = (period["temperatureUnit"] as? String)?.uppercased() == "C"
            let chance = (period["probabilityOfPrecipitation"] as? [String: Any])?["value"] as? NSNumber
            return RampForecastHour(
                start: start,
                end: end,
                temperatureF: isCelsius ? temperature * 9 / 5 + 32 : temperature,
                windMph: highestNumber(in: period["windSpeed"] as? String),
                precipitationChance: chance?.intValue ?? 0,
                summary: period["shortForecast"] as? String ?? ""
            )
        }
    }

    /// "10 mph" is 10, "5 to 15 mph" is 15.
    static func highestNumber(in text: String?) -> Double {
        (text ?? "")
            .split { !$0.isNumber }
            .compactMap { Double($0) }
            .max() ?? 0
    }

    /// api.weather.gov "/alerts/active?point=..."
    static func alerts(from data: Data, now: Date = Date()) -> [NWSAlert] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else { return [] }
        let formatter = ISO8601DateFormatter()
        var seen = Set<String>()
        return features
            .compactMap { feature -> NWSAlert? in
                guard let p = feature["properties"] as? [String: Any],
                      let event = p["event"] as? String else { return nil }
                let ends = (p["ends"] as? String ?? p["expires"] as? String).flatMap(formatter.date)
                if let ends, ends <= now { return nil }
                return NWSAlert(
                    id: p["id"] as? String ?? event,
                    event: event,
                    severity: p["severity"] as? String ?? "Unknown",
                    starts: (p["onset"] as? String ?? p["effective"] as? String).flatMap(formatter.date),
                    ends: ends,
                    details: p["description"] as? String ?? "",
                    instruction: p["instruction"] as? String
                )
            }
            .sorted { $0.rank > $1.rank }
            // The same warning is often listed once per update; show it once.
            .filter { seen.insert($0.event).inserted }
    }
}

/// An official National Weather Service watch, warning or advisory.
struct NWSAlert: Identifiable, Equatable {
    let id: String
    /// "Winter Storm Warning"
    let event: String
    /// Extreme, Severe, Moderate, Minor or Unknown.
    let severity: String
    let starts: Date?
    let ends: Date?
    let details: String
    let instruction: String?

    var rank: Int {
        switch severity {
        case "Extreme": return 4
        case "Severe": return 3
        case "Moderate": return 2
        case "Minor": return 1
        default: return 0
        }
    }

    var isSerious: Bool { rank >= 3 }
}
