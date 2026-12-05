//
//  WeatherPView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/19/25.
//
//  Live Bangor weather card. Reads from WeatherService, which refreshes on its
//  own; this view only displays it and shows how old the report is.
//

import SwiftUI

struct WeatherPView: View {
    @ObservedObject var service: WeatherService

    // Read the user's preference from Settings
    @AppStorage("useAviationWeather") private var useAviationWeather = false
    // Re-draw when units or the home airport change in Settings.
    @AppStorage(SettingsKeys.temperatureUnit) private var temperatureUnit = TemperatureUnit.fahrenheit
    @AppStorage(SettingsKeys.speedUnit) private var speedUnit = SpeedUnit.knots
    @AppStorage(SettingsKeys.distanceUnit) private var distanceUnit = DistanceUnit.nauticalMiles
    @AppStorage(SettingsKeys.homeAirportCode) private var homeAirportCode = HomeAirport.bangor.code

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Weather at \(homeAirportCode)", systemImage: "cloud.sun.fill") {
                Button {
                    Task { await service.refresh(force: true) }
                } label: {
                    if service.isLoading {
                        ProgressView().tint(AppTheme.accent)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .disabled(service.isLoading)
                .accessibilityLabel("Refresh weather")
            }

            VStack(alignment: .leading, spacing: 14) {
                if let report = service.report {
                    header(report)

                    if useAviationWeather {
                        aviationDetails(report)
                    } else {
                        consumerDetails(report)
                    }

                    footer(report)
                } else if service.isLoading {
                    HStack(spacing: 10) {
                        ProgressView().tint(AppTheme.accent)
                        Text("Fetching latest conditions…")
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppTheme.warning)
                        Text("No weather data available.")
                            .foregroundStyle(AppTheme.secondaryText)
                            .font(.callout)
                    }
                }

                if let error = service.errorMessage {
                    InlineNotice(text: error)
                } else if service.isReportStale {
                    InlineNotice(
                        text: "\(homeAirportCode) hasn't issued a new report in over an hour. Conditions may have changed.",
                        systemImage: "clock.badge.exclamationmark"
                    )
                }
            }
            .glassCard()
        }
    }

    // MARK: - Pieces

    private func header(_ report: METARReport) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: report.symbolName)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 40))
                .frame(width: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text(report.temperatureC.map { Units.temperature(celsius: $0) } ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .contentTransition(.numericText())
                Text(report.summary)
                    .font(.headline)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            if let category = report.flightCategory {
                StatusPill(text: category, color: color(forCategory: category))
                    .accessibilityLabel("Flight category \(category)")
            }
        }
        .animation(.easeInOut, value: report.temperatureF)
    }

    private func consumerDetails(_ report: METARReport) -> some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            WeatherCard(
                title: "Feels Like",
                value: report.feelsLikeF.map { Units.temperature(fahrenheit: $0) } ?? "—",
                subtitle: feelsLikeNote(report)
            )
            WeatherCard(
                title: "Wind",
                value: windValue(report),
                subtitle: windNote(report)
            )
            WeatherCard(
                title: "Visibility",
                value: report.visibility.map { Units.visibility(statuteMiles: $0) } ?? "—",
                subtitle: visibilityNote(report)
            )
            WeatherCard(
                title: "Humidity",
                value: report.relativeHumidity.map { "\(Int($0.rounded()))%" } ?? "—",
                subtitle: report.dewpointC.map { "Dew point \(Units.temperature(celsius: $0))" } ?? ""
            )
        }
    }

    private func aviationDetails(_ report: METARReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let raw = report.rawText {
                Text(raw)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(AppTheme.primaryText)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            infoRow("Wind", windValue(report))
            infoRow("Visibility", report.visibility.map { "\($0) SM" } ?? "—")
            infoRow("Ceiling", report.ceilingFeet.map { "\($0.formatted()) ft" } ?? "None")
            infoRow("Clouds", cloudsText(report))
            infoRow("Temp / Dew", tempDewText(report))
            infoRow("Altimeter", altimeterText(report))
        }
    }

    private func footer(_ report: METARReport) -> some View {
        // Re-render every 30 s so "x min ago" stays right without a refetch.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.up.forward")
                if let observed = report.observedAt {
                    Text("Observed \(observed.relativeAgeText(now: context.date))")
                }
                if let fetched = service.lastFetched {
                    Text("· Checked \(fetched.relativeAgeText(now: context.date))")
                }
            }
            .font(.caption2)
            .foregroundStyle(AppTheme.tertiaryText)
        }
    }

    // MARK: - Text helpers

    private func windValue(_ report: METARReport) -> String {
        if report.isCalm { return "Calm" }
        // Aviation view always uses knots, like the METAR itself.
        func format(_ knots: Int) -> String {
            useAviationWeather ? "\(knots) kt" : Units.speed(knots: Double(knots))
        }
        let speed = report.windSpeedKnots.map(format) ?? "—"
        let direction: String
        if report.windIsVariable {
            direction = "Variable"
        } else if let degrees = report.windDirection {
            direction = useAviationWeather ? String(format: "%03d°", degrees) : compassPoint(degrees)
        } else {
            direction = ""
        }
        var text = direction.isEmpty ? speed : "\(direction) \(speed)"
        if let gust = report.windGustKnots {
            text += useAviationWeather ? ", gusts \(gust)" : ", gusts \(format(gust))"
        }
        return text
    }

    private func windNote(_ report: METARReport) -> String {
        let speed = max(report.windSpeedKnots ?? 0, report.windGustKnots ?? 0)
        switch speed {
        case 0: return "Still air."
        case 1..<8: return "Light breeze."
        case 8..<16: return "Breezy."
        case 16..<25: return "Windy."
        default: return "Strong winds."
        }
    }

    private func feelsLikeNote(_ report: METARReport) -> String {
        guard let actual = report.temperatureF, let feels = report.feelsLikeF else { return "" }
        let diff = Int((feels - actual).rounded())
        if diff <= -3 { return "Wind makes it feel colder." }
        if diff >= 3 { return "Humidity makes it feel warmer." }
        return "Similar to the actual temperature."
    }

    private func visibilityNote(_ report: METARReport) -> String {
        let miles = Double(report.visibility?.trimmingCharacters(in: CharacterSet(charactersIn: "+ ")) ?? "") ?? 10
        switch miles {
        case ..<1: return "Very poor visibility."
        case ..<3: return "Reduced visibility."
        case ..<6: return "Somewhat hazy."
        default: return "Clear view."
        }
    }

    private func cloudsText(_ report: METARReport) -> String {
        guard !report.clouds.isEmpty else { return "Clear" }
        return report.clouds
            .map { layer in
                layer.baseFeet.map { "\(layer.cover) \($0.formatted())" } ?? layer.cover
            }
            .joined(separator: ", ")
    }

    private func tempDewText(_ report: METARReport) -> String {
        let t = report.temperatureC.map { String(format: "%.0f°C", $0) } ?? "—"
        let d = report.dewpointC.map { String(format: "%.0f°C", $0) } ?? "—"
        return "\(t) / \(d)"
    }

    private func altimeterText(_ report: METARReport) -> String {
        guard let inHg = report.altimeterInHg, let hPa = report.altimeterHPa else { return "—" }
        return String(format: "%.2f inHg (%.0f hPa)", inHg, hPa)
    }

    private func compassPoint(_ degrees: Int) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((Double(degrees % 360) / 45).rounded()) % points.count
        return "From \(points[index])"
    }

    private func color(forCategory category: String) -> Color {
        switch category {
        case "VFR": return AppTheme.positive
        case "MVFR": return AppTheme.accent
        case "IFR": return AppTheme.danger
        case "LIFR": return Color(red: 0.85, green: 0.45, blue: 1.0)
        default: return AppTheme.secondaryText
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(localizing: label)
                .foregroundStyle(AppTheme.secondaryText)
            Spacer()
            Text(value)
                .foregroundStyle(AppTheme.primaryText)
                .multilineTextAlignment(.trailing)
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
            Text(localizing: title)
                .textCase(.uppercase)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.tertiaryText)

            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(localizing: subtitle)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
