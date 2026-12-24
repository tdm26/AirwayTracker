//
//  AirportStatusView.swift
//  Airwaytracker
//
//  Home screen card for BGR's delay status, and a full screen with BGR plus
//  the hubs its flights connect through.
//

import SwiftUI

/// Small card for Home: BGR's status in one line, tap for all airports.
struct AirportStatusCard: View {
    @ObservedObject private var service = AirportDelayService.shared

    var body: some View {
        NavigationLink(destination: AirportStatusView()) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: hasTrouble ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(iconColor)
                    Text("Airport Status")
                        .font(.headline)
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    if let bangor = service.bangor {
                        StatusPill(text: bangor.headline.uppercased(), color: color(for: bangor))
                    } else if service.isLoading {
                        ProgressView().tint(AppTheme.accent)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryText)
                }

                if let bangor = service.bangor {
                    if let runway = bangor.runwayInUse {
                        Label(runway, systemImage: "road.lanes")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    if let wind = bangor.metar.flatMap(BangorRunways.favored), wind.crosswindKnots > 0 {
                        Label("Runway \(wind.runway): \(wind.crosswindText)", systemImage: "wind")
                            .font(.caption)
                            .foregroundStyle(wind.severity == .light ? AppTheme.secondaryText : AppTheme.warning)
                    }
                    if let deicing = bangor.deicing {
                        Label("De-icing: \(deicing)", systemImage: "snowflake")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }

                if !hubsWithDelays.isEmpty {
                    Label("Delays at \(hubsWithDelays.joined(separator: ", "))", systemImage: "clock.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(AppTheme.warning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task { await service.refresh() }
    }

    private var hubsWithDelays: [String] {
        service.statuses.filter { $0.code != "BGR" && $0.hasDelays }.map(\.code)
    }

    /// A warning sign only when something is wrong; it used to show on good days too.
    private var hasTrouble: Bool {
        guard let bangor = service.bangor else { return false }
        return bangor.hasDelays || bangor.deicing != nil
    }

    private var iconColor: Color {
        guard let bangor = service.bangor else { return AppTheme.accent }
        return color(for: bangor)
    }
}

/// Full screen: every airport's FAA status, runway and de-icing.
struct AirportStatusView: View {
    @ObservedObject private var service = AirportDelayService.shared

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let errorText = service.errorText {
                        InlineNotice(text: errorText)
                    }

                    if service.statuses.isEmpty && service.isLoading {
                        ProgressView("Loading airport status…")
                            .tint(AppTheme.accent)
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }

                    NavigationLink(destination: BangorWeatherDetailView()) {
                        BangorWeatherLinkCard(metar: service.bangor?.metar)
                    }
                    .buttonStyle(.plain)

                    ForEach(service.statuses) { status in
                        AirportStatusRow(status: status)
                    }

                    if let updated = service.lastUpdated {
                        Text("Updated \(updated.relativeAgeText()). Delays from the FAA. Runway and de-icing are estimated from the live weather.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.tertiaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, AppTheme.screenPadding)
                .padding(.vertical, 12)
            }
            .refreshable { await service.refresh(force: true) }
        }
        .navigationTitle("Airport Status")
        .navigationBarTitleDisplayMode(.inline)
        .task { await service.refresh() }
    }
}

/// Entry point to BGR's decoded weather, runway crosswind, forecast and live ATC.
struct BangorWeatherLinkCard: View {
    let metar: METARReport?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.bubble.fill")
                .font(.title2)
                .foregroundStyle(AppTheme.accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("BGR weather in plain English")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        var parts: [String] = []
        if let wind = metar.flatMap(BangorRunways.favored) {
            parts.append("Runway \(wind.runway): \(wind.crosswindText.lowercased())")
        }
        parts.append("Forecast and live tower and ground audio")
        return parts.joined(separator: ". ")
    }
}

struct AirportStatusRow: View {
    let status: AirportStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(status.code)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(status.name)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                Spacer()
                StatusPill(text: status.headline.uppercased(), color: color(for: status))
            }

            ForEach(status.events) { event in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: icon(for: event.kind))
                        .foregroundStyle(event.isSevere ? AppTheme.danger : AppTheme.warning)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.kind.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        Text(event.detail)
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let runway = status.runwayInUse {
                Label(runway, systemImage: "road.lanes")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            if let deicing = status.deicing {
                Label("De-icing: \(deicing)", systemImage: "snowflake")
                    .font(.caption)
                    .foregroundStyle(AppTheme.accent)
            }

            if let metar = status.metar {
                Text(metar.summary)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.tertiaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
    }

    private func icon(for kind: FAAAirportEvent.Kind) -> String {
        switch kind {
        case .groundStop: return "hand.raised.fill"
        case .groundDelay: return "hourglass"
        case .departureDelay: return "airplane.departure"
        case .arrivalDelay: return "airplane.arrival"
        case .closure: return "xmark.octagon.fill"
        case .deicing: return "snowflake"
        case .other: return "info.circle.fill"
        }
    }
}

private func color(for status: AirportStatus) -> Color {
    if status.events.contains(where: \.isSevere) { return AppTheme.danger }
    if status.hasDelays { return AppTheme.warning }
    return AppTheme.positive
}

#Preview {
    NavigationStack { AirportStatusView() }
}
