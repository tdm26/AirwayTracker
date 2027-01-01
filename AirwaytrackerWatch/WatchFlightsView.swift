//
//  WatchFlightsView.swift
//  AirwaytrackerWatch
//

import SwiftUI

struct WatchFlightsView: View {
    @EnvironmentObject private var model: WatchFlightsModel
    @State private var turnToEnd: RampGlance.Turn?

    var body: some View {
        NavigationStack {
            List {
                rampSections

                if model.snapshot.flights.isEmpty, model.ramp.turns.isEmpty, model.ramp.arrivals.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "airplane")
                            .font(.title2)
                            .foregroundStyle(.blue)
                        Text("No flights yet")
                            .font(.headline)
                        Text("Track or star a flight in Airwaytracker on your iPhone.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                }

                section("Tracking", model.snapshot.tracking)
                section("Friends", model.snapshot.friends)
                section("Favorites", model.snapshot.favorites)

                if model.snapshot.generatedAt != .distantPast {
                    Text(footer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Flights")
            .navigationDestination(for: FlightGlance.self) { flight in
                // The newest copy, so an open flight keeps up with the iPhone.
                WatchFlightDetailView(flight: model.snapshot.flights.first { $0.id == flight.id } ?? flight)
            }
            .confirmationDialog(
                "Off block?",
                isPresented: Binding(get: { turnToEnd != nil }, set: { if !$0 { turnToEnd = nil } }),
                titleVisibility: .visible
            ) {
                Button("Off block") {
                    if let turn = turnToEnd { model.offBlock(turn) }
                    turnToEnd = nil
                }
                Button("Cancel", role: .cancel) { turnToEnd = nil }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.refresh()
                    } label: {
                        if model.isRefreshing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .accessibilityLabel("Refresh")
                }
            }
        }
        .onAppear { model.refresh() }
    }

    @ViewBuilder
    private var rampSections: some View {
        if !model.ramp.turns.isEmpty {
            Section("Turns in progress") {
                ForEach(model.ramp.turns) { turn in
                    Button { turnToEnd = turn } label: { WatchTurnRow(turn: turn) }
                        .accessibilityHint("Ends the turn")
                }
                if model.phoneUnreachable {
                    Text("Bring your iPhone near to end a turn.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }

        if !model.ramp.arrivals.isEmpty {
            Section("Your shift") {
                // Aircraft drop off the list as they land.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let upcoming = model.ramp.upcoming(at: context.date)
                    if upcoming.isEmpty {
                        Text("No more arrivals")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(upcoming) { WatchArrivalRow(arrival: $0) }
                        }
                    }
                }
            }
        }
    }

    private var footer: String {
        let age = max(model.snapshot.generatedAt, model.ramp.generatedAt).formatted(.relative(presentation: .named))
        return model.phoneUnreachable ? "iPhone not nearby · updated \(age)" : "Updated \(age)"
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ flights: [FlightGlance]) -> some View {
        if !flights.isEmpty {
            Section(title) {
                ForEach(flights) { flight in
                    NavigationLink(value: flight) {
                        WatchFlightRow(flight: flight)
                    }
                }
            }
        }
    }
}

/// "Gate 3" and a running timer, red once it's past the target.
struct WatchTurnRow: View {
    let turn: RampGlance.Turn

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(turn.gateLabel)
                    .font(.headline)
                Text(turn.onBlock, style: .timer)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(context.date > turn.targetEnd ? .red : .green)
                Text("of \(turn.targetMinutes) min")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct WatchArrivalRow: View {
    let arrival: RampGlance.Arrival

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(arrival.label)
                    .font(.headline)
                Spacer()
                Text(arrival.time, style: .time)
                    .font(.footnote.monospacedDigit())
            }
            HStack {
                Text(arrival.origin)
                Spacer()
                Text(arrival.gateLabel ?? "Gate TBD")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let departs = arrival.departs {
                HStack(spacing: 4) {
                    Image(systemName: "airplane.departure")
                    Text(departs, style: .time)
                    if arrival.isTight == true {
                        Text("Tight turn")
                    }
                }
                .font(.caption2)
                .foregroundStyle(arrival.isTight == true ? Color.orange : Color.secondary)
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct WatchFlightRow: View {
    let flight: FlightGlance

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(flight.flightLabel)
                    .font(.headline)
                Spacer()
                Text(flight.scheduledTime)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let owner = flight.ownerName {
                Text(owner)
                    .font(.caption2)
                    .foregroundStyle(.blue)
            }
            Text(flight.route)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(flight.status)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(flight.tone.color)
                .lineLimit(2)
            if flight.kind != .favorite, flight.progress > 0 {
                ProgressView(value: min(max(flight.progress, 0), 1))
                    .tint(flight.tone.color)
            }
        }
        .padding(.vertical, 2)
    }
}

struct WatchFlightDetailView: View {
    let flight: FlightGlance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(flight.flightLabel)
                    .font(.title3.weight(.bold))
                Text(flight.route)
                    .foregroundStyle(.secondary)
                Text(flight.status)
                    .font(.headline)
                    .foregroundStyle(flight.tone.color)

                if flight.kind != .favorite {
                    ProgressView(value: min(max(flight.progress, 0), 1))
                        .tint(flight.tone.color)
                }

                Divider()

                row(flight.isArrival ? "From" : "To", flight.city)
                row("Scheduled", flight.scheduledTime)
                if let eta = flight.eta {
                    row(flight.isArrival ? "ETA" : "ETD", eta.formatted(date: .omitted, time: .shortened))
                }
                if let gate = flight.gate { row("Gate", gate) }
                if let type = flight.aircraftType { row("Aircraft", type) }
                if let tail = flight.tailNumber { row("Tail", tail) }
                if let owner = flight.ownerName { row("Tracked by", owner) }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle(flight.flightLabel)
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(.footnote)
    }
}

extension FlightGlance.Tone {
    var color: Color {
        switch self {
        case .normal: return .blue
        case .good: return .green
        case .warning: return .orange
        case .bad: return .red
        }
    }
}
