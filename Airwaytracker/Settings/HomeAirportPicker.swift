//
//  HomeAirportPicker.swift
//  Airwaytracker
//
//  Search and pick the home airport. Used by onboarding and Settings.
//

import SwiftUI

struct HomeAirportPicker: View {
    /// Called with the picked airport (already saved).
    var onPicked: (HomeAirport) -> Void = { _ in }

    @StateObject private var search = AirportSearchService()
    @State private var query = ""
    @State private var selectedCode = HomeAirport.current.code

    var body: some View {
        List {
            if search.results.isEmpty {
                Section(query.count >= 2 ? "No matches yet" : "Popular airports") {
                    ForEach(RadarAirport.seedAirports) { airport in
                        row(airport)
                    }
                }
            } else {
                Section("Results") {
                    ForEach(search.results) { airport in
                        row(airport)
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Airport name, city or code")
        .onChange(of: query) { _, newValue in
            search.updateSearch(for: newValue)
        }
        .appScreenBackground()
        .navigationTitle("Home Airport")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ airport: RadarAirport) -> some View {
        Button {
            let home = HomeAirport(airport)
            home.save()
            selectedCode = home.code
            onPicked(home)
        } label: {
            HStack(spacing: 12) {
                Text(airport.displayCode)
                    .font(.headline.monospaced())
                    .frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(airport.name)
                        .font(.subheadline)
                        .lineLimit(1)
                    if !airport.subtitle.isEmpty {
                        Text(airport.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if airport.displayCode == selectedCode {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Selected")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
