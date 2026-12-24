//
//  FlightSearchDetailView.swift
//  Airwaytracker
//
//  Full status for any flight found by search, plus "Where's my plane":
//  the earlier flights the same aircraft is flying today, so a late
//  inbound plane shows up before the airline posts the delay.
//

import MapKit
import SwiftUI

struct FlightSearchDetailView: View {
    private let query: FlightNumberQuery
    private let date: Date
    private let flightId: String?

    @State private var flight: FlightStatsFlight?
    @State private var errorText: String?
    @State private var isLoading = false

    private let refreshTimer = Timer.publish(every: 120, on: .main, in: .common).autoconnect()

    init(flight: FlightStatsFlight) {
        self.query = FlightNumberQuery(carrierCode: flight.carrierCode, number: flight.flightNumber)
        self.date = flight.searchDate
        self.flightId = flight.flightId
        _flight = State(initialValue: flight)
    }

    @State private var mapAngle = MapCameraAngle()

    init(query: FlightNumberQuery, date: Date, flightId: String? = nil) {
        self.query = query
        self.date = date
        self.flightId = flightId
    }

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let flight {
                        header(flight)
                        timesCard(flight)
                        if let position = flight.lastPosition, flight.hasDeparted, !flight.isLanded {
                            positionMap(position, flight: flight)
                        }
                        aircraftCard(flight)
                        WheresMyPlaneSection(flight: flight)
                    } else if isLoading {
                        ProgressView("Loading \(query.title)…")
                            .tint(AppTheme.accent)
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if let errorText {
                        InlineNotice(text: errorText)
                        Button("Try Again") { Task { await load() } }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, AppTheme.screenPadding)
                .padding(.vertical, 12)
            }
            .refreshable { await load() }
        }
        .navigationTitle(query.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if flight == nil { await load() }
        }
        .onReceive(refreshTimer) { _ in
            Task { await load() }
        }
    }

    @MainActor
    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            flight = try await FlightStatsClient.flight(
                carrier: query.carrierCode,
                number: query.number,
                date: date,
                flightId: flightId
            )
            errorText = nil
        } catch {
            // Keep showing what we had if a refresh fails.
            if flight == nil { errorText = error.localizedDescription }
        }
    }

    // MARK: Cards

    private func header(_ flight: FlightStatsFlight) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(flight.departure.code) → \(flight.arrival.code)")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text("\(flight.departure.city) to \(flight.arrival.city)")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                StatusPill(text: flight.statusLabel, color: flight.statusTint)
            }
            if let operatedBy = flight.operatedBy {
                Text(operatedBy)
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryText)
            }
            if let phase = flight.phase, flight.hasDeparted, !flight.isLanded {
                Label(phase, systemImage: "location.north.line.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.positive)
            }
            if let updated = flight.lastUpdatedText {
                Text(updated)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .glassCard()
    }

    private func timesCard(_ flight: FlightStatsFlight) -> some View {
        VStack(spacing: 14) {
            endpointRow(flight.departure, title: "Departs", delay: flight.departureDelayMinutes)
            Divider().overlay(AppTheme.cardStroke)
            endpointRow(flight.arrival, title: "Arrives", delay: flight.arrivalDelayMinutes)
        }
        .glassCard()
    }

    private func endpointRow(_ endpoint: FlightStatsEndpoint, title: String, delay: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(localizing: title)
                    .textCase(.uppercase)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.tertiaryText)
                Spacer()
                if delay >= 15 {
                    StatusPill(text: "\(delay) MIN LATE", color: AppTheme.warning)
                }
            }
            Text(endpoint.name)
                .font(.headline)
                .foregroundStyle(AppTheme.primaryText)
            HStack(alignment: .top, spacing: 18) {
                detail("Scheduled", endpoint.scheduledText ?? "—")
                detail(endpoint.estimatedActualTitle ?? "Estimated", endpoint.estimatedActualText ?? "—")
            }
            HStack(spacing: 18) {
                detail("Terminal", endpoint.terminal ?? "—")
                detail("Gate", endpoint.gate ?? "—")
                if let baggage = endpoint.baggage {
                    detail("Bags", baggage)
                }
            }
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(localizing: label)
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryText)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
        }
    }

    private func positionMap(_ position: CLLocationCoordinate2D, flight: FlightStatsFlight) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Where it is now", systemImage: "map.fill")
            Map(initialPosition: .region(MKCoordinateRegion(
                center: position,
                span: MKCoordinateSpan(latitudeDelta: 6, longitudeDelta: 6)
            ))) {
                Annotation(flight.title, coordinate: position) {
                    mapArtwork(flight)
                        .frame(width: 56, height: 56)
                        .shadow(color: .black.opacity(0.3), radius: 3, x: 0, y: 2)
                }
            }
            .onMapCameraChange(frequency: .continuous) { context in
                let next = mapAngle.following(context.camera)
                if next != mapAngle { mapAngle = next }
            }
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let altitude = flight.lastAltitudeFeet {
                Text("Altitude about \(altitude.formatted()) ft")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .glassCard()
    }

    /// From above and pointing the way it flies, like on every other map.
    /// Without a known direction it is the same side view as in the card.
    private func mapArtwork(_ flight: FlightStatsFlight) -> AircraftSpriteView {
        var picture = artwork(flight)
        if let heading = flight.lastHeadingDegrees {
            picture = AircraftSpriteView(
                model: picture.model,
                headingDegrees: heading - mapAngle.heading,
                camera: .map(pitchDegrees: mapAngle.pitch)
            )
        }
        return picture
    }

    /// This type of plane in the airline's colors.
    private func artwork(_ flight: FlightStatsFlight) -> AircraftSpriteView {
        .portrait(
            typeCode: flight.equipmentCode,
            typeDescription: flight.equipmentName,
            airline: flight.callsign,
            airlineName: flight.carrierName
        )
    }

    private func aircraftCard(_ flight: FlightStatsFlight) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Aircraft", systemImage: "airplane")
            if flight.equipmentName != nil || flight.equipmentCode != nil {
                artwork(flight)
                    .frame(width: 190, height: 190)
                    .padding(.vertical, -44)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: 18) {
                detail("Type", flight.equipmentName ?? flight.equipmentCode ?? "Not posted yet")
            }
            HStack(spacing: 18) {
                detail("Tail", flight.tailNumber ?? "Not assigned yet")
                if let callsign = flight.callsign {
                    detail("Callsign", callsign)
                }
            }
            if !flight.codeshares.isEmpty {
                Text("Also sold as \(flight.codeshares.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

// MARK: - Where's my plane

/// The aircraft's earlier flights today and what they mean for this one.
struct WheresMyPlaneSection: View {
    let flight: FlightStatsFlight

    @State private var day: AircraftDay?
    @State private var errorText: String?
    @State private var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Where's my plane?", systemImage: "airplane.arrival")

            if let tail = flight.tailNumber {
                if let day {
                    let outlook = InboundOutlook.make(for: flight, day: day)
                    summary(outlook, tail: tail)
                    if !outlook.earlierLegs.isEmpty {
                        Text("Earlier today")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.tertiaryText)
                        ForEach(outlook.earlierLegs.reversed()) { leg in
                            AircraftLegRow(leg: leg, highlight: isInbound(leg, outlook) ? "INBOUND" : nil)
                        }
                    }
                } else if isLoading {
                    HStack(spacing: 8) {
                        ProgressView().tint(AppTheme.accent)
                        Text("Finding \(tail)…")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                } else if let errorText {
                    Text(errorText)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            } else {
                Text("The airline hasn't assigned a plane to this flight yet. That usually happens the day before or a few hours ahead. Check back closer to departure.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
        .task(id: flight.tailNumber) { await load() }
    }

    private func isInbound(_ leg: AircraftLeg, _ outlook: InboundOutlook) -> Bool {
        if case .inbound(let inbound) = outlook.state { return inbound.id == leg.id }
        return false
    }

    @MainActor
    private func load() async {
        guard let tail = flight.tailNumber, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            day = try await AircraftDayService.shared.day(for: tail)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    @ViewBuilder
    private func summary(_ outlook: InboundOutlook, tail: String) -> some View {
        switch outlook.state {
        case .onThisFlight:
            InlineNotice(
                text: "\(tail) is flying this flight now.",
                systemImage: "checkmark.circle.fill",
                color: AppTheme.positive
            )

        case .finished:
            InlineNotice(
                text: "This flight has landed. \(tail)'s earlier flights today are below.",
                systemImage: "checkmark.circle.fill",
                color: AppTheme.positive
            )

        case .tooEarly:
            InlineNotice(
                text: "This flight is more than 10 hours away, so \(tail) may fly other trips first. Check back on the day to see the flight that brings it in.",
                systemImage: "clock.fill",
                color: AppTheme.accent
            )

        case .waiting:
            InlineNotice(
                text: "\(tail) hasn't flown another flight before this one today, so it's likely already waiting at \(flight.departure.code).",
                systemImage: "parkingsign.circle.fill",
                color: AppTheme.accent
            )

        case .inbound(let leg):
            let arrivalText = outlook.inboundArrival.map { $0.formatted(date: .omitted, time: .shortened) }
            let where_ = leg.flight?.arrival.code ?? leg.destinationCode ?? flight.departure.code
            let status = leg.isAirborne
                ? "\(tail) is in the air on \(leg.routeText)"
                : (leg.landing != nil ? "\(tail) already landed from \(leg.routeText)" : "\(tail) is next flying \(leg.routeText)")
            let eta = arrivalText.map { leg.landing == nil ? ", due at \(where_) about \($0)" : "" } ?? ""

            if let late = outlook.likelyDelayMinutes, late > 0 {
                InlineNotice(
                    text: "\(status)\(eta). With at least \(InboundOutlook.minimumTurnMinutes) minutes needed to turn the plane, this flight could leave about \(late) minutes late.",
                    systemImage: "exclamationmark.triangle.fill",
                    color: AppTheme.warning
                )
            } else {
                InlineNotice(
                    text: "\(status)\(eta). That leaves enough time to turn around for an on-time departure.",
                    systemImage: "checkmark.circle.fill",
                    color: AppTheme.positive
                )
            }
        }
    }
}
