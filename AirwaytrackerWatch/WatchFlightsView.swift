//
//  WatchFlightsView.swift
//  AirwaytrackerWatch
//

import SwiftUI

struct WatchFlightsView: View {
    @EnvironmentObject private var model: WatchFlightsModel

    var body: some View {
        NavigationStack {
            List {
                if model.snapshot.flights.isEmpty {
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
                WatchFlightDetailView(flight: flight)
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

    private var footer: String {
        let age = model.snapshot.generatedAt.formatted(.relative(presentation: .named))
        return model.phoneUnreachable ? "iPhone not nearby · updated \(age)" : "Updated \(age)"
    }

    @ViewBuilder
    private func section(_ title: String, _ flights: [FlightGlance]) -> some View {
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

    private func row(_ title: String, _ value: String) -> some View {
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
