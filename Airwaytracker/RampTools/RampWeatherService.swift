//
//  RampWeatherService.swift
//  Airwaytracker
//
//  Official weather alerts and the hourly forecast for Bangor, from the
//  National Weather Service (api.weather.gov: free, no key, US government).
//  The last good forecast is saved on the phone for when there's no signal.
//

import Foundation

@MainActor
final class RampWeatherService: ObservableObject {
    static let shared = RampWeatherService()

    @Published private(set) var alerts: [NWSAlert] = []
    @Published private(set) var hours: [RampForecastHour] = []

    private var lastFetched: Date?
    private var isLoading = false
    private var hourlyURL: URL?

    private static let cacheName = "ramp.nws.hourly.v1"

    private init() {
        if let saved = OfflineCache.load(Self.cacheName) {
            hours = NWSParser.hours(from: saved.data)
        }
    }

    /// Fetches at most every 10 minutes unless forced.
    func refresh(force: Bool = false) async {
        if isLoading { return }
        if !force, let lastFetched, Date().timeIntervalSince(lastFetched) < 10 * 60 { return }
        isLoading = true
        defer { isLoading = false }

        let airport = HomeAirport.bangor
        let point = String(format: "%.4f,%.4f", airport.latitude, airport.longitude)

        async let alertData = Self.fetch(URL(string: "https://api.weather.gov/alerts/active?point=\(point)"))
        async let forecastData = fetchHourly(point: point)
        let (newAlerts, newForecast) = await (alertData, forecastData)

        if let newAlerts {
            alerts = NWSParser.alerts(from: newAlerts)
        } else {
            // Couldn't check: keep what's still running, drop what has ended.
            alerts.removeAll { ($0.ends ?? .distantFuture) <= Date() }
        }
        if let newForecast {
            let parsed = NWSParser.hours(from: newForecast)
            if !parsed.isEmpty {
                hours = parsed
                OfflineCache.save(newForecast, as: Self.cacheName)
            }
        }
        if newAlerts != nil, newForecast != nil { lastFetched = Date() }
    }

    /// The forecast address depends on a map grid the service can renumber, so
    /// ask for it once per launch instead of hard-coding it.
    private func fetchHourly(point: String) async -> Data? {
        if hourlyURL == nil,
           let data = await Self.fetch(URL(string: "https://api.weather.gov/points/\(point)")),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let properties = root["properties"] as? [String: Any],
           let address = properties["forecastHourly"] as? String {
            hourlyURL = URL(string: address)
        }
        return await Self.fetch(hourlyURL)
    }

    private nonisolated static func fetch(_ url: URL?) async -> Data? {
        guard let url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Airwaytracker iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/geo+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
