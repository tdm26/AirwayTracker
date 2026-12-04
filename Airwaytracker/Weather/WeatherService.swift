//
//  WeatherService.swift
//  Airwaytracker
//
//  Live METAR for the home airport (Bangor unless changed in Settings) from
//  aviationweather.gov. Refreshes every 5 minutes while the Home screen is
//  showing, when the app comes back to the foreground, and on pull-to-refresh.
//  Keeps the last good report if a refresh fails, and saves it on the phone so
//  the card isn't empty when the app opens without signal.
//

import Foundation

struct CloudLayer: Equatable {
    let cover: String      // FEW, SCT, BKN, OVC, OVX, CLR, SKC
    let baseFeet: Int?
}

struct METARReport: Equatable {
    let station: String
    let stationName: String?
    let rawText: String?
    let observedAt: Date?

    let temperatureC: Double?
    let dewpointC: Double?
    /// nil when variable or calm.
    let windDirection: Int?
    let windIsVariable: Bool
    let windSpeedKnots: Int?
    let windGustKnots: Int?
    /// Statute miles as reported, e.g. "10+" or "3".
    let visibility: String?
    let altimeterHPa: Double?
    /// Present-weather codes, e.g. "-SN BR".
    let weather: String?
    let clouds: [CloudLayer]
    /// VFR, MVFR, IFR, LIFR.
    let flightCategory: String?

    // MARK: Parsing (aviationweather.gov /api/data/metar?format=json)

    init?(json: [String: Any]) {
        func number(_ key: String) -> Double? {
            if let n = json[key] as? NSNumber { return n.doubleValue }
            if let s = json[key] as? String {
                return Double(s.trimmingCharacters(in: CharacterSet(charactersIn: "+ ")))
            }
            return nil
        }

        guard let station = json["icaoId"] as? String ?? json["stationId"] as? String else { return nil }
        self.station = station
        self.stationName = json["name"] as? String
        self.rawText = json["rawOb"] as? String

        if let obs = number("obsTime") {
            observedAt = Date(timeIntervalSince1970: obs)
        } else if let text = json["reportTime"] as? String {
            observedAt = METARReport.parseISODate(text)
        } else {
            observedAt = nil
        }

        temperatureC = number("temp")
        dewpointC = number("dewp")

        // wdir is a number, or "VRB" for variable winds.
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

        // The API reports hPa; very old payloads used inHg (~29.92).
        if let altim = number("altim") {
            altimeterHPa = altim < 50 ? altim * 33.8639 : altim
        } else {
            altimeterHPa = nil
        }

        let wx = (json["wxString"] as? String)?.trimmingCharacters(in: .whitespaces)
        weather = (wx?.isEmpty ?? true) ? nil : wx

        clouds = (json["clouds"] as? [[String: Any]] ?? []).compactMap { layer -> CloudLayer? in
            guard let cover = layer["cover"] as? String else { return nil }
            let base = (layer["base"] as? NSNumber)?.intValue
            return CloudLayer(cover: cover.uppercased(), baseFeet: base)
        }

        flightCategory = (json["fltCat"] as? String)?.uppercased()
    }

    private static func parseISODate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        // "2026-12-03 05:53:00"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)
    }

    // MARK: Friendly values

    var temperatureF: Double? { temperatureC.map { $0 * 9 / 5 + 32 } }
    var dewpointF: Double? { dewpointC.map { $0 * 9 / 5 + 32 } }

    /// Wind chill (NWS formula, needs mph) at or below 50°F, heat index at or
    /// above 80°F, otherwise the air temperature.
    var feelsLikeF: Double? {
        guard let t = temperatureF else { return nil }
        let mph = Double(windSpeedKnots ?? 0) * 1.15078

        if t <= 50, mph >= 3 {
            return 35.74 + 0.6215 * t - 35.75 * pow(mph, 0.16) + 0.4275 * t * pow(mph, 0.16)
        }
        if t >= 80, let rh = relativeHumidity {
            return -42.379 + 2.04901523 * t + 10.14333127 * rh
                - 0.22475541 * t * rh - 0.00683783 * t * t
                - 0.05481717 * rh * rh + 0.00122874 * t * t * rh
                + 0.00085282 * t * rh * rh - 0.00000199 * t * t * rh * rh
        }
        return t
    }

    /// Percent, from temperature and dew point.
    var relativeHumidity: Double? {
        guard let t = temperatureC, let td = dewpointC else { return nil }
        let rh = 100 * exp((17.625 * td) / (243.04 + td)) / exp((17.625 * t) / (243.04 + t))
        return min(max(rh, 0), 100)
    }

    var altimeterInHg: Double? { altimeterHPa.map { $0 / 33.8639 } }

    /// Lowest broken/overcast layer, the "ceiling".
    var ceilingFeet: Int? {
        clouds
            .filter { ["BKN", "OVC", "OVX"].contains($0.cover) }
            .compactMap(\.baseFeet)
            .min()
    }

    var isCalm: Bool { (windSpeedKnots ?? 0) == 0 }

    /// Plain-language summary like "Light snow" or "Mostly cloudy".
    var summary: String {
        if let wx = weather?.uppercased() {
            let intensity = wx.hasPrefix("-") ? "Light " : (wx.hasPrefix("+") ? "Heavy " : "")
            if wx.contains("TS") { return "Thunderstorms" }
            if wx.contains("FZRA") || wx.contains("FZDZ") { return "Freezing rain" }
            if wx.contains("SN") { return intensity + (intensity.isEmpty ? "Snow" : "snow") }
            if wx.contains("RA") { return intensity + (intensity.isEmpty ? "Rain" : "rain") }
            if wx.contains("DZ") { return "Drizzle" }
            if wx.contains("PL") || wx.contains("GR") || wx.contains("GS") { return "Ice pellets" }
            if wx.contains("FG") { return "Fog" }
            if wx.contains("BR") { return "Mist" }
            if wx.contains("HZ") { return "Haze" }
        }

        let covers = Set(clouds.map(\.cover))
        if covers.contains("OVC") || covers.contains("OVX") { return "Overcast" }
        if covers.contains("BKN") { return "Mostly cloudy" }
        if covers.contains("SCT") { return "Partly cloudy" }
        if covers.contains("FEW") { return "Mostly clear" }
        return "Clear"
    }

    /// SF Symbol for the summary.
    var symbolName: String {
        let s = summary.lowercased()
        if s.contains("thunder") { return "cloud.bolt.rain.fill" }
        if s.contains("freezing") || s.contains("ice") { return "cloud.sleet.fill" }
        if s.contains("snow") { return "cloud.snow.fill" }
        if s.contains("rain") || s.contains("drizzle") { return "cloud.rain.fill" }
        if s.contains("fog") || s.contains("mist") || s.contains("haze") { return "cloud.fog.fill" }
        if s.contains("overcast") || s.contains("mostly cloudy") { return "cloud.fill" }
        if s.contains("partly") || s.contains("mostly clear") { return isNight ? "cloud.moon.fill" : "cloud.sun.fill" }
        return isNight ? "moon.stars.fill" : "sun.max.fill"
    }

    /// Rough day/night for Bangor so a clear night doesn't show a sun.
    private var isNight: Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let hour = calendar.component(.hour, from: observedAt ?? Date())
        return hour < 6 || hour >= 18
    }
}

@MainActor
final class WeatherService: ObservableObject {
    static let shared = WeatherService()

    @Published private(set) var report: METARReport?
    @Published private(set) var isLoading = false
    @Published private(set) var lastFetched: Date?
    @Published private(set) var errorMessage: String?

    /// ICAO id of the home airport, e.g. "KBGR".
    var stationID: String { HomeAirport.current.weatherStationID }
    /// When the shown report was downloaded, if it came from the saved copy.
    @Published private(set) var savedCopyDate: Date?
    /// METARs are issued hourly (more often in bad weather); 5 minutes catches
    /// specials quickly without hammering the API.
    private let refreshInterval: TimeInterval = 5 * 60
    private var autoRefreshTask: Task<Void, Never>?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private init() {
        restoreSavedReport()
    }

    private func cacheName(for station: String) -> String { "weather.metar.\(station)" }

    /// Shows the last saved report for the home airport right away.
    private func restoreSavedReport() {
        guard let saved = OfflineCache.load(cacheName(for: stationID)),
              let json = try? JSONSerialization.jsonObject(with: saved.data) as? [String: Any],
              let parsed = METARReport(json: json) else { return }
        report = parsed
        savedCopyDate = saved.savedAt
    }

    /// True when the latest observation is more than ~75 minutes old.
    var isReportStale: Bool {
        guard let observed = report?.observedAt else { return false }
        return Date().timeIntervalSince(observed) > 75 * 60
    }

    /// Start refreshing every few minutes. Call from onAppear.
    func startAutoRefresh() {
        guard autoRefreshTask == nil else { return }
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let interval = self?.refreshInterval ?? 300
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    /// Stop the timer. Call from onDisappear.
    func stopAutoRefresh() {
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
    }

    /// Fetch now. Skips if we fetched under a minute ago, unless forced.
    func refresh(force: Bool = false) async {
        if isLoading { return }
        let station = stationID
        // The home airport changed: drop the old airport's report.
        if let current = report?.station, current.uppercased() != station {
            report = nil
            lastFetched = nil
            savedCopyDate = nil
            restoreSavedReport()
        } else if !force, let lastFetched, Date().timeIntervalSince(lastFetched) < 60 {
            return
        }

        isLoading = true
        defer { isLoading = false }

        var components = URLComponents(string: "https://aviationweather.gov/api/data/metar")!
        components.queryItems = [
            URLQueryItem(name: "ids", value: station),
            URLQueryItem(name: "format", value: "json")
        ]

        do {
            var request = URLRequest(url: components.url!)
            request.setValue("Airwaytracker iOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)

            if let http = response as? HTTPURLResponse, http.statusCode == 204 {
                throw WeatherError.noReport
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw WeatherError.http(http.statusCode)
            }

            guard
                let array = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                let first = array.first,
                let parsed = METARReport(json: first)
            else {
                throw WeatherError.noReport
            }

            report = parsed
            lastFetched = Date()
            savedCopyDate = nil
            errorMessage = nil
            if let saved = try? JSONSerialization.data(withJSONObject: first) {
                OfflineCache.save(saved, as: cacheName(for: station))
            }
        } catch is CancellationError {
            // View went away mid-fetch; nothing to report.
        } catch let error as URLError where error.code == .cancelled {
            // Same as above, from URLSession.
        } catch {
            if report == nil {
                errorMessage = "Couldn't load weather. Pull down to try again."
            } else if let saved = savedCopyDate {
                errorMessage = "Couldn't refresh. Showing the report saved \(saved.relativeAgeText())."
            } else {
                errorMessage = "Couldn't refresh. Showing the last report."
            }
            CrashReporting.log("METAR fetch failed for \(station): \(error.localizedDescription)")
            print("METAR fetch failed:", error.localizedDescription)
        }
    }

    private enum WeatherError: Error {
        case noReport
        case http(Int)
    }
}
