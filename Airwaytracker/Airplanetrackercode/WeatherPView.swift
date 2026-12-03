//
//  WeatherPView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/19/25.
//
import SwiftUI
import CoreLocation

struct WeatherPView: View {

    @Binding var isLoading: Bool

    var temperature: String?
    var feelsLike: String?      // <-- must exist
    var skyCondition: String?
    var wind: String?
    var visibility: String?
    var pressure: String?
    var lastUpdated: Date? = nil

    // Read the user's preference from Settings
    @AppStorage("useAviationWeather") private var useAviationWeather = false

    var body: some View {

        VStack(alignment: .leading, spacing: 10) {

            // HEADER
            HStack {
                Text("Weather @ BGR")
                    .font(.headline)
                    .foregroundColor(.white)

                Spacer()

                if let updated = lastUpdated {
                    Text(updated.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .padding(.horizontal)

            Group {
                if isLoading {
                    loadingView
                } else if useAviationWeather {
                    aviationView        // ✈️ Original version
                } else {
                    consumerView        // 🌤 Friendlier version
                }
            }
            .padding()
            .background(Color.black.opacity(0.35))
            .cornerRadius(14)
            .padding(.horizontal)
        }
    }

    // MARK: - ✈️ AVIATION VIEW (your old UI)
    @ViewBuilder
    private var aviationView: some View {
        if let temp = temperature,
           let cond = skyCondition {

            HStack(alignment: .top, spacing: 14) {

                Image(systemName: symbol(for: cond))
                    .font(.system(size: 34))
                    .foregroundColor(.yellow)

                VStack(alignment: .leading, spacing: 6) {

                    Text("Bangor Intl — BGR")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.9))

                    Text("\(temp) • \(cond)")
                        .font(.title3.weight(.medium))
                        .foregroundColor(.white)

                    Divider().background(Color.white.opacity(0.4))

                    infoRow(label: "Wind", value: wind ?? "—")
                    infoRow(label: "Visibility", value: visibility ?? "—")

                    if let pressure = pressure {
                        infoRow(label: "Pressure", value: pressure)
                    }
                }

                Spacer()
            }

        } else {
            noDataView
        }
    }

    // MARK: - 🌤 CONSUMER VIEW
    @ViewBuilder
    private var consumerView: some View {
        if let temp = temperature {

            VStack(alignment: .leading, spacing: 14) {

                // ─── Header line (same as before)
                HStack(alignment: .top, spacing: 14) {

                    Image(systemName: symbol(for: skyCondition))
                        .font(.system(size: 34))
                        .foregroundColor(.yellow)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Bangor Intl — BGR")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.9))

                        Text(readableSummary)
                            .font(.title3.weight(.medium))
                            .foregroundColor(.white)
                    }

                    Spacer()
                }

                Divider().background(Color.white.opacity(0.4))

                // ─── Apple-style cards
                VStack(spacing: 12) {

                    HStack(spacing: 12) {
                        WeatherCard(
                            title: "Feels Like",
                            value: (feelsLike ?? computedFeelsLike ?? temperature ?? "—"),
                            subtitle: "Actual: \(temperature ?? "—")"
                        )


                        WeatherCard(
                            title: "Visibility",
                            value: readableVisibility,
                            subtitle: "Perfectly clear view."
                        )
                    }

                    HStack(spacing: 12) {
                        WeatherCard(
                            title: "Wind",
                            value: readableWind,
                            subtitle: "Light breeze right now."
                        )

                        WeatherCard(
                            title: "Pressure",
                            value: readablePressure,
                            subtitle: "Normal atmospheric pressure."
                        )
                    }
                }
            }

        } else {
            noDataView
        }
    }


    // MARK: - Helpers (user-friendly text)

    private var readableSummary: String {
        "\(readableSky)"
    }

    private var readableSky: String {
        let cond = skyCondition?.lowercased() ?? ""

        if cond.contains("ovc") || cond.contains("overcast") { return "Overcast" }
        if cond.contains("few") { return "Mostly clear" }
        if cond.contains("bkn") || cond.contains("scattered") { return "Partly cloudy" }
        if cond.contains("rain") { return "Rain" }
        if cond.contains("snow") { return "Snow" }

        return skyCondition ?? "—"
    }

    private var readableWind: String {
        wind?.replacingOccurrences(of: "kt", with: "knots") ?? "Calm"
    }

    private var readableVisibility: String {
        visibility ?? "Good"
    }

    private var readablePressure: String {
        pressure?.replacingOccurrences(of: "hPa", with: "mb") ?? "—"
    }

    // MARK: - Shared components

    private var loadingView: some View {
        HStack(spacing: 10) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .white))
            Text("Fetching latest conditions…")
                .foregroundColor(.white.opacity(0.85))
        }
    }

    private var noDataView: some View {
        VStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.yellow)
            Text("No weather data available.")
                .foregroundColor(.white.opacity(0.8))
                .font(.callout)
        }
    }
    
    
    
    private var computedFeelsLike: String? {

        let numericTemp = temperature?
            .components(separatedBy: CharacterSet(charactersIn: "-0123456789.").inverted)
            .joined()

        guard
            let tempF = Double(numericTemp ?? ""),
            let windStr = wind
        else {
            return nil
        }

        // Extract ONLY the wind speed
        let windValue: Double = {
            let numbers = windStr
                .components(separatedBy: CharacterSet.decimalDigits.inverted)
                .compactMap { Double($0) }

            return numbers.last ?? 0
        }()

        // Apply wind-chill formula only when valid
        if tempF <= 50 && windValue >= 3 {
            let feels =
                35.74
                + (0.6215 * tempF)
                - 35.75 * pow(windValue, 0.16)
                + 0.4275 * tempF * pow(windValue, 0.16)

            return String(format: "%.0f°", feels)
        }

        return nil
    }



    
    
    
    

    func symbol(for condition: String?) -> String {
        guard let cond = condition?.lowercased() else { return "cloud" }

        switch cond {
        case "clear", "clear sky":
            return "sun.max.fill"
        case "few clouds":
            return "cloud.sun.fill"
        case "scattered clouds":
            return "cloud.sun"
        case "broken clouds", "overcast":
            return "cloud.fill"
        case _ where cond.contains("rain"):
            return "cloud.rain.fill"
        case _ where cond.contains("snow"):
            return "cloud.snow.fill"
        default:
            return "cloud"
        }
    }

    @ViewBuilder
    func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label + ":")
                .foregroundColor(.white.opacity(0.8))
            Text(value)
                .foregroundColor(.white)
        }
        .font(.callout)
    }
}
struct WeatherCard: View {
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))

            Text(value)
                .font(.title3.bold())
                .foregroundColor(.white)

            Text(subtitle)
                .font(.caption)
                .foregroundColor(.white.opacity(0.9))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.12))
        .cornerRadius(14)
    }
}
