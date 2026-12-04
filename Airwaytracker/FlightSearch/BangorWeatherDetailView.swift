//
//  BangorWeatherDetailView.swift
//  Airwaytracker
//
//  BGR weather in plain English, crosswind on each runway end, the TAF
//  forecast, and live ATC audio for tower and ground.
//
//  ATC audio: LiveATC.net's terms don't allow apps to play or link straight
//  to their audio streams without permission, so this screen opens the
//  KBGR page on LiveATC (or their own app) and credits them. If LiveATC
//  ever grants permission, an in-app player can go here instead.
//

import SwiftUI

struct BangorWeatherDetailView: View {
    @ObservedObject private var airports = AirportDelayService.shared
    @ObservedObject private var taf = BangorTAFService.shared
    @State private var showRawMETAR = false
    @State private var showRawTAF = false

    private let bangorTime = TimeZone(identifier: "America/New_York") ?? .current

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    currentSection
                    runwaySection
                    forecastSection
                    BangorATCSection()

                    Text("Weather from aviationweather.gov (NOAA). Crosswind is worked out from the reported wind; it's a guide, not for flight planning.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, AppTheme.screenPadding)
                .padding(.vertical, 12)
            }
            .refreshable {
                await airports.refresh(force: true)
                await taf.refresh(force: true)
            }
        }
        .navigationTitle("BGR Weather & ATC")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task {
            await airports.refresh()
            await taf.refresh()
        }
    }

    // MARK: Now

    private var metar: METARReport? { airports.bangor?.metar }

    private var currentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Right now", systemImage: "cloud.sun.fill")
            VStack(alignment: .leading, spacing: 8) {
                if let metar {
                    HStack {
                        Image(systemName: metar.symbolName)
                            .symbolRenderingMode(.multicolor)
                            .font(.title2)
                        Text(metar.summary)
                            .font(.headline)
                            .foregroundStyle(AppTheme.primaryText)
                        Spacer()
                        if let category = metar.flightCategory {
                            StatusPill(text: category, color: categoryColor(category))
                        }
                    }
                    ForEach(metar.plainEnglishLines, id: \.self) { line in
                        bullet(line)
                    }
                    if let observed = metar.observedAt {
                        Text("Observed \(observed.relativeAgeText())")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                    if let raw = metar.rawText {
                        rawToggle(title: "Show the coded METAR", raw: raw, isOn: $showRawMETAR)
                    }
                } else if airports.isLoading {
                    ProgressView("Loading weather…")
                        .tint(.white)
                        .foregroundStyle(AppTheme.secondaryText)
                } else {
                    InlineNotice(text: airports.errorText ?? "No current report for BGR. Pull down to try again.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 14)
        }
    }

    // MARK: Runways

    private var runwaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Runway wind", systemImage: "road.lanes")
            VStack(alignment: .leading, spacing: 12) {
                if let metar {
                    let winds = BangorRunways.winds(for: metar)
                    if winds.isEmpty {
                        bullet((metar.windSpeedKnots ?? 0) == 0
                               ? "Calm: no crosswind on either end of runway 15/33."
                               : "Wind is light and changing direction, so crosswind can't be worked out. Either end of 15/33 can be used.")
                    } else {
                        let favored = BangorRunways.favored(for: metar)?.runway
                        ForEach(winds) { wind in
                            runwayRow(wind, isFavored: wind.runway == favored)
                        }
                    }
                } else {
                    Text("Waiting for the weather report.")
                        .font(.callout)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 14)
        }
    }

    private func runwayRow(_ wind: RunwayWind, isFavored: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Runway \(wind.runway)")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                if isFavored {
                    StatusPill(text: "LIKELY IN USE", color: AppTheme.positive)
                }
                Spacer()
                StatusPill(text: severityText(wind.severity), color: severityColor(wind.severity))
            }
            Text(wind.crosswindText)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
            Text(wind.headwindText)
                .font(.subheadline)
                .foregroundStyle(wind.headwindKnots < 0 ? AppTheme.warning : AppTheme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Forecast

    private var forecastSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Forecast (TAF)", systemImage: "calendar.badge.clock")
            VStack(alignment: .leading, spacing: 14) {
                if let report = taf.report {
                    ForEach(report.periods) { period in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(period.timeHeading(timeZone: bangorTime))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.primaryText)
                            let lines = period.plainEnglishLines
                            if lines.isEmpty {
                                bullet("No change")
                            } else {
                                ForEach(lines, id: \.self) { bullet($0) }
                            }
                        }
                    }
                    if let issued = report.issued {
                        Text("Issued \(issued.relativeAgeText()). Times are Bangor local time.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                    if let raw = report.rawText {
                        rawToggle(title: "Show the coded TAF", raw: raw, isOn: $showRawTAF)
                    }
                } else if taf.isLoading {
                    ProgressView("Loading forecast…")
                        .tint(.white)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                if let error = taf.errorText {
                    InlineNotice(text: error)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 14)
        }
    }

    // MARK: Pieces

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(AppTheme.accent)
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rawToggle(title: String, raw: String, isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation { isOn.wrappedValue.toggle() }
            } label: {
                Label(isOn.wrappedValue ? "Hide the code" : title,
                      systemImage: isOn.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.caption)
                    .foregroundStyle(AppTheme.accent)
            }
            .buttonStyle(.plain)
            if isOn.wrappedValue {
                Text(raw)
                    .font(.caption.monospaced())
                    .foregroundStyle(AppTheme.tertiaryText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func categoryColor(_ category: String) -> Color {
        switch category.uppercased() {
        case "VFR": return AppTheme.positive
        case "MVFR": return AppTheme.accent
        case "IFR": return AppTheme.warning
        default: return AppTheme.danger
        }
    }

    private func severityText(_ severity: RunwayWind.Severity) -> String {
        switch severity {
        case .light: return "LIGHT"
        case .moderate: return "MODERATE"
        case .strong: return "STRONG"
        }
    }

    private func severityColor(_ severity: RunwayWind.Severity) -> Color {
        switch severity {
        case .light: return AppTheme.positive
        case .moderate: return AppTheme.warning
        case .strong: return AppTheme.danger
        }
    }
}

// MARK: - Live ATC

/// BGR frequencies and a way to listen live. Links to LiveATC's KBGR page
/// rather than a stream, as their terms ask, with credit to LiveATC.net.
struct BangorATCSection: View {
    @Environment(\.openURL) private var openURL

    private struct Frequency: Identifiable {
        let name: String
        let mhz: String
        var id: String { name }
    }

    /// From the FAA Chart Supplement for BGR.
    private static let frequencies: [Frequency] = [
        Frequency(name: "Tower", mhz: "120.7"),
        Frequency(name: "Ground", mhz: "121.9"),
        Frequency(name: "ATIS", mhz: "127.75"),
        Frequency(name: "Clearance", mhz: "119.9"),
        Frequency(name: "Approach / Departure", mhz: "118.925 · 124.5")
    ]

    private static let liveATCPage = URL(string: "https://www.liveatc.net/search/?icao=KBGR")!
    private static let liveATCHome = URL(string: "https://www.liveatc.net")!
    /// LiveATC Air Radio, LiveATC's own app.
    private static let liveATCApp = URL(string: "https://apps.apple.com/app/id317809458")!

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Live ATC", systemImage: "headphones")
            VStack(alignment: .leading, spacing: 12) {
                Text("Listen to Bangor tower and ground live. Audio is run by volunteers on LiveATC.net and can be offline at times.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    openURL(Self.liveATCPage)
                } label: {
                    Label("Listen to BGR on LiveATC.net", systemImage: "play.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(AppTheme.primaryText)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens LiveATC.net in Safari")

                Button {
                    openURL(Self.liveATCApp)
                } label: {
                    Label("Get the LiveATC app", systemImage: "arrow.down.app")
                        .font(.caption)
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Self.frequencies) { item in
                        HStack {
                            Text(item.name)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text(item.mhz)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                Button {
                    openURL(Self.liveATCHome)
                } label: {
                    Text("Audio provided by LiveATC.net")
                        .font(.caption2)
                        .underline()
                        .foregroundStyle(AppTheme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 14)
        }
    }
}

#Preview {
    NavigationStack { BangorWeatherDetailView() }
}
