//
//  RampWeatherCard.swift
//  Airwaytracker
//
//  "Ramp conditions" on My Shift: official warnings, what the weather outside
//  means for the crew right now, and what to expect over the shift.
//

import SwiftUI

struct RampWeatherCard: View {
    /// The shift to forecast (now, or the next one).
    let window: DateInterval

    @ObservedObject private var service = RampWeatherService.shared
    @ObservedObject private var airport = AirportDelayService.shared
    @State private var openAlert: NWSAlert?

    private var advisories: [RampAdvisory] {
        guard let metar = airport.bangor?.metar,
              // An old report says nothing about the ramp right now.
              let observed = metar.observedAt, Date().timeIntervalSince(observed) < 2 * 60 * 60
        else { return [] }
        return RampWeatherLogic.advisories(for: metar.rampInput)
    }

    private var outlook: RampShiftOutlook? {
        RampShiftOutlook(hours: service.hours, window: window)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Ramp conditions", systemImage: "cloud.sun.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                if let metar = airport.bangor?.metar, let temperature = metar.temperatureF {
                    Text(Units.temperature(fahrenheit: temperature, showScale: true))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.primaryText)
                }
            }

            ForEach(service.alerts) { alert in
                Button { openAlert = alert } label: { alertRow(alert) }
                    .buttonStyle(.plain)
            }

            ForEach(advisories) { advisory in
                advisoryRow(advisory)
            }

            if advisories.isEmpty, service.alerts.isEmpty, airport.bangor?.metar != nil {
                Label("Nothing to watch out for right now", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.positive)
            }

            if let outlook {
                Divider()
                outlookRows(outlook)
            }

            Text("Airport report and National Weather Service forecast. It can't see every lightning strike, so your station's ramp closure always comes first.")
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
        .task {
            async let status: Void = airport.refresh()
            async let forecast: Void = service.refresh()
            _ = await (status, forecast)
        }
        .sheet(item: $openAlert) { alert in
            NWSAlertSheet(alert: alert)
        }
    }

    // MARK: Rows

    private func alertRow(_ alert: NWSAlert) -> some View {
        let color = alert.isSerious ? AppTheme.danger : AppTheme.warning
        return HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: alert.event)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                if let ends = alert.ends {
                    Group {
                        if let starts = alert.starts, starts > Date() {
                            Text("\(NWSAlertSheet.dayTime(starts)) to \(NWSAlertSheet.dayTime(ends))")
                        } else {
                            Text("Until \(NWSAlertSheet.dayTime(ends))")
                        }
                    }
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.tertiaryText)
                .accessibilityHidden(true)
        }
        .padding(10)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
        .contentShape(Rectangle())
    }

    private func advisoryRow(_ advisory: RampAdvisory) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: advisory.symbolName)
                .foregroundStyle(color(for: advisory.level))
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(localizing: advisory.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(localizing: advisory.detail)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func outlookRows(_ outlook: RampShiftOutlook) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Over your shift")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.secondaryText)

            if outlook.coldest.feelsLikeF <= 50 {
                outlookLine(
                    "Feels like \(Units.temperature(fahrenheit: outlook.coldest.feelsLikeF, showScale: true)) at the coldest, around \(RampFormat.time(outlook.coldest.start))",
                    symbol: "thermometer.snowflake"
                )
            } else {
                outlookLine(
                    "Up to \(Units.temperature(fahrenheit: outlook.warmest.temperatureF, showScale: true)), around \(RampFormat.time(outlook.warmest.start))",
                    symbol: "thermometer.sun"
                )
            }
            if outlook.windiest.windMph >= 15 {
                outlookLine(
                    "Wind to \(Int(outlook.windiest.windMph)) mph, around \(RampFormat.time(outlook.windiest.start))",
                    symbol: "wind"
                )
            }
            if let thunder = outlook.firstThunder {
                outlookLine("Thunder possible from \(RampFormat.time(thunder.start))", symbol: "cloud.bolt")
            }
            if let wet = outlook.firstWet {
                outlookLine(
                    "\(wet.summary) (\(wet.precipitationChance)%) from \(RampFormat.time(wet.start))",
                    symbol: wet.temperatureF <= 34 ? "cloud.snow" : "cloud.rain"
                )
            }
        }
    }

    private func outlookLine(_ text: LocalizedStringKey, symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(AppTheme.accent)
        }
        .font(.subheadline)
        .foregroundStyle(AppTheme.primaryText)
    }

    private func color(for level: RampAdvisory.Level) -> Color {
        switch level {
        case .danger: return AppTheme.danger
        case .caution: return AppTheme.warning
        case .note: return AppTheme.accent
        }
    }
}

// MARK: - Alert details

private struct NWSAlertSheet: View {
    let alert: NWSAlert
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let ends = alert.ends {
                        Label("Until \(Self.dayTime(ends))", systemImage: "clock")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    if let instruction = alert.instruction, !instruction.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("What to do")
                                .font(.headline)
                            Text(verbatim: Self.unwrapped(instruction))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(padding: 14)
                    }
                    Text(verbatim: Self.unwrapped(alert.details))
                    Text("From the National Weather Service")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
                .font(.subheadline)
                .foregroundStyle(AppTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AppTheme.screenPadding)
            }
            .background(AppBackground())
            .navigationTitle(Text(verbatim: alert.event))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// The service breaks lines at 69 letters; keep only the paragraph breaks.
    static func unwrapped(_ text: String) -> String {
        text.components(separatedBy: "\n\n")
            .map { $0.replacingOccurrences(of: "\n", with: " ") }
            .joined(separator: "\n\n")
    }

    /// "Thu 7:00 PM" in Bangor time.
    static func dayTime(_ date: Date) -> String {
        formatter.string(from: date)
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = RampShift.bangorTimeZone
        formatter.dateFormat = "EEE h:mm a"
        return formatter
    }()
}

extension METARReport {
    /// This report as the ramp advisories need it.
    var rampInput: RampWeatherInput {
        RampWeatherInput(
            temperatureF: temperatureF,
            dewpointF: dewpointF,
            windMph: windSpeedKnots.map { Double($0) * 1.15078 },
            gustMph: windGustKnots.map { Double($0) * 1.15078 },
            visibilityMiles: RampWeatherLogic.visibilityMiles(visibility),
            weatherCodes: weather
        )
    }
}
