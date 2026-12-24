//
//  AircraftDetailView.swift
//  Airwaytrack
//
//  Created by CodeU on 12/6/25.
//

import Foundation
import SwiftUI
import CoreLocation
import UIKit

enum AircraftAudience: String, CaseIterable, Identifiable {
    case traveler = "Traveler"
    case ramp = "Ramp"

    var id: String { rawValue }
}

struct AircraftDetailView: View {
    let aircraft: Aircraft
    let airport: RadarAirport
    let trail: [CLLocationCoordinate2D]
    let routeStatus: String
    @Binding var audience: AircraftAudience
    let onClose: () -> Void
    let onFocusPlane: () -> Void
    let onFocusAirport: () -> Void

    @State private var isExpanded = false

    private var aircraftName: String {
        resolveAircraftInfo(type: aircraft.typeCode)?.name
        ?? aircraft.typeDescription
        ?? aircraft.typeCode
        ?? "Unknown aircraft"
    }

    private var callsignTitle: String {
        aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
    }

    private var operatorLabel: String {
        aircraft.operatorName ?? "Public ADS-B feed"
    }

    /// "2014 (12 yr)".
    private var builtLabel: String? {
        guard let year = aircraft.yearBuilt else { return nil }
        let age = Calendar.current.component(.year, from: Date()) - year
        guard age > 0 else { return "\(year)" }
        return String(localized: "\(String(year)) (\(age) yr)")
    }

    private var altitudeLabel: String {
        guard let altitude = aircraft.altitude else { return "Unknown" }
        return Units.altitude(feet: altitude / 0.3048)
    }

    private var speedLabel: String {
        guard let speed = aircraft.speedKnots else { return "Unknown" }
        return Units.speed(knots: speed)
    }

    private var headingLabel: String {
        guard let heading = aircraft.displayHeading else { return "Unknown" }
        return "\(Int(heading.rounded())) deg"
    }

    private var verticalRateLabel: String {
        guard let rate = aircraft.verticalRateFPM else { return "Unknown" }
        let rounded = Int(rate.rounded())
        if rounded == 0 { return "Level" }
        return "\(rounded) fpm"
    }

    private var distanceLabel: String {
        let nm = aircraft.distanceNauticalMiles
        ?? (distanceMeters(from: aircraft.coordinate, to: airport.coordinate) / 1852)
        return Units.distance(nauticalMiles: nm)
    }

    private var lastSeenLabel: String {
        let seconds = max(0, Int(Date().timeIntervalSince(aircraft.lastSeen)))
        if seconds < 60 {
            return "\(seconds)s ago"
        }
        return "\(seconds / 60)m ago"
    }

    private var lastPositionAgeLabel: String {
        guard let age = aircraft.lastPositionAge else { return "Unknown" }
        if age < 60 {
            return "\(Int(age.rounded()))s"
        }
        return "\(Int((age / 60).rounded()))m"
    }

    private var trailLabel: String {
        if trail.count <= 1 {
            return "Starting path"
        }
        return "\(trail.count) points"
    }

    private var aircraftSummaryLabel: String {
        let type = aircraft.typeCode ?? aircraftName
        let tail = aircraft.registration

        return [type, tail]
            .compactMap { value in
                guard let value, value.isEmpty == false else { return nil }
                return value
            }
            .joined(separator: " • ")
    }

    private var cardMaxHeight: CGFloat {
        let screenHeight = UIScreen.main.bounds.height
        // Room for the red emergency notice at the top of the card.
        let emergencyExtra: CGFloat = aircraft.emergencySquawk == nil ? 0 : 76
        return isExpanded
            ? min(460 + emergencyExtra, screenHeight * 0.62)
            : min(190 + emergencyExtra, screenHeight * 0.34)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if let squawk = aircraft.emergencySquawk {
                EmergencyDetailNotice(squawk: squawk)
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(operatorLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Text(aircraftSummaryLabel.isEmpty ? aircraftName : aircraftSummaryLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(routeStatus)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                AircraftPhotoView(icao24: aircraft.icao24)
            }

            compactMetrics

            HStack(spacing: 10) {
                Button(action: onFocusPlane) {
                    Label("Zoom Plane", systemImage: "scope")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    setExpanded(!isExpanded)
                } label: {
                    Label(
                        isExpanded ? "Hide details" : "More details",
                        systemImage: isExpanded ? "chevron.up" : "chevron.down"
                    )
                }
                .buttonStyle(.bordered)
            }
            .font(.caption.weight(.semibold))

            if isExpanded {
                expandedDetails
            }
        }
        .padding(14)
        .frame(maxHeight: cardMaxHeight, alignment: .top)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18))
        )
        .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 10)
        .onAppear {
            logCardMode("compact")
        }
        .onChange(of: aircraft.icao24) { _, _ in
            isExpanded = false
            logCardMode("compact")
        }
        .task(id: aircraft.icao24) {
            await AircraftPhotoService.shared.load(
                icao24: aircraft.icao24,
                registration: aircraft.registration
            )
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(callsignTitle)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer()

            Button {
                print("[AircraftCard] closed")
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    private var compactMetrics: some View {
        HStack(spacing: 6) {
            metricPill(altitudeLabel, systemImage: "arrow.up.right")
            metricPill(speedLabel, systemImage: "speedometer")
            metricPill(distanceLabel, systemImage: "mappin.and.ellipse")
        }
    }

    private var expandedDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()

            Picker("Audience", selection: $audience) {
                ForEach(AircraftAudience.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    if audience == .traveler {
                        travelerRows
                    } else {
                        rampRows
                    }

                    detailRow("Status", routeStatus)
                    detailRow("Airport", airport.displayName)

                    Button(action: onFocusAirport) {
                        Label("Zoom \(airport.displayCode)", systemImage: "mappin.and.ellipse")
                    }
                    .buttonStyle(.bordered)
                    .font(.caption.weight(.semibold))
                    .padding(.top, 2)
                }
            }
        }
    }

    private func metricPill(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.16), in: Capsule())
    }

    private func setExpanded(_ expanded: Bool) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            isExpanded = expanded
        }
        logCardMode(expanded ? "expanded" : "compact")
    }

    private func logCardMode(_ mode: String) {
        print("[AircraftCard] selected=\(callsignTitle) mode=\(mode)")
    }

    private var travelerRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            detailRow("Aircraft", aircraftName)
            detailRow("Tail", aircraft.registration ?? "Unknown")
            if let builtLabel { detailRow("Built", builtLabel) }
            detailRow("Altitude", altitudeLabel)
            detailRow("Speed", speedLabel)
            detailRow("Heading", headingLabel)
            detailRow("Airport", airport.displayName)
            detailRow("Distance", distanceLabel)
            detailRow("Trail", trailLabel)
        }
    }

    private var rampRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            detailRow("ICAO24", aircraft.icao24.uppercased())
            detailRow("Tail", aircraft.registration ?? "Unknown")
            if let builtLabel { detailRow("Built", builtLabel) }
            detailRow("Type", aircraft.typeCode ?? "Unknown")
            detailRow("Vertical", verticalRateLabel)
            detailRow("Category", aircraft.category ?? "Unknown")
            detailRow("Squawk", aircraft.squawk ?? "Unknown")
            detailRow("Emergency", aircraft.emergencySquawk.map { "\($0.title) (\($0.code))" } ?? "None")
            detailRow("Feed", aircraft.confirmingSources.isEmpty ? aircraft.source : aircraft.confirmingSources.joined(separator: " + "))
            detailRow("Seen", lastSeenLabel)
            detailRow("Last Pos", lastPositionAgeLabel)
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(localizing: title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .leading)

            Text(value)
                .font(.caption)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
    }
}

private func distanceMeters(from lhs: CLLocationCoordinate2D,
                            to rhs: CLLocationCoordinate2D) -> CLLocationDistance {
    CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
        .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
}
