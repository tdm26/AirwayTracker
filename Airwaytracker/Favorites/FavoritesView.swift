//
//  FavoritesView.swift
//  Airwaytracker
//
//  Your starred flights and how each one is doing today.
//

import SwiftUI
import UIKit

struct FavoritesView: View {
    @ObservedObject private var store = FavoritesStore.shared
    @ObservedObject private var fetcher = FlightFetcher.shared

    @State private var shareInfo: FlightShareInfo?
    @State private var pendingRemove: FavoriteFlight?

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    if let error = store.lastError {
                        InlineNotice(text: error)
                            .onTapGesture { store.lastError = nil }
                    }

                    if store.favorites.isEmpty {
                        emptyState
                    } else {
                        section("Arrivals", systemImage: "airplane.arrival", items: store.favorites.filter(\.isArrival))
                        section("Departures", systemImage: "airplane.departure", items: store.favorites.filter { !$0.isArrival })
                    }
                }
                .padding(AppTheme.screenPadding)
            }
            .refreshable {
                await MainActor.run { fetcher.fetchBGR() }
            }
        }
        .navigationTitle("Favorites")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            store.start()
            // The board is shared with Home, so it may already be fresh.
            store.ingest(fetcher)
            fetcher.fetchBGRIfStale()
        }
        .onChange(of: fetcher.lastUpdated) { store.ingest(fetcher) }
        .onChange(of: store.favorites) { store.ingest(fetcher) }
        .sheet(item: $shareInfo) { info in
            FlightShareSheet(info: info)
        }
        .confirmationDialog(
            "Remove this favorite?",
            isPresented: Binding(
                get: { pendingRemove != nil },
                set: { if !$0 { pendingRemove = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let favorite = pendingRemove { store.remove(favorite) }
                pendingRemove = nil
            }
            Button("Cancel", role: .cancel) { pendingRemove = nil }
        }
    }

    // MARK: Pieces

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "star")
                .font(.system(size: 44))
                .foregroundStyle(AppTheme.warning)
                .accessibilityHidden(true)
            Text("No favorites yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text("Tap the star on any flight in the Bangor board. It stays here every day, on all your devices, until you remove it.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
            NavigationLink(destination: FlightListView()) {
                Label("Open Flight Board", systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.accent)
        }
        .frame(maxWidth: .infinity)
        .glassCard(padding: 24)
    }

    @ViewBuilder
    private func section(_ title: String, systemImage: String, items: [FavoriteFlight]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title, systemImage: systemImage)
                ForEach(items) { favorite in
                    card(favorite)
                }
            }
        }
    }

    private func card(_ favorite: FavoriteFlight) -> some View {
        let today = store.todayStatus[favorite.id]
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "star.fill")
                .foregroundStyle(AppTheme.warning)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(favorite.displayFlightNumber)
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                Text(favorite.routeText)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                HStack(spacing: 14) {
                    if let gate = today?.gate {
                        Text("Gate \(gate)")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Button {
                        shareInfo = FlightShareInfo(favorite: favorite, today: today)
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .tint(AppTheme.accent)
                    Button {
                        pendingRemove = favorite
                    } label: {
                        Label("Remove", systemImage: "star.slash")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .tint(AppTheme.secondaryText)
                }
                .padding(.top, 2)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text(today?.time ?? favorite.usualTime)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.primaryText)
                if let today {
                    StatusPill(text: today.status, color: color(for: today))
                } else {
                    StatusPill(text: fetcher.lastUpdated == nil ? "Loading…" : "Not today", color: AppTheme.tertiaryText)
                }
            }
        }
        .glassCard()
        .contextMenu {
            Button {
                shareInfo = FlightShareInfo(favorite: favorite, today: today)
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button(role: .destructive) {
                pendingRemove = favorite
            } label: {
                Label("Remove Favorite", systemImage: "star.slash")
            }
        }
    }

    private func color(for status: FavoriteBoardStatus) -> Color {
        if status.isCancelled { return AppTheme.danger }
        let s = status.status.uppercased()
        if s.contains("LANDED") || s.contains("ARRIVED") || s.contains("DEPARTED") { return AppTheme.positive }
        if s.contains(":") || s.contains("DELAY") { return AppTheme.warning }
        return AppTheme.accent
    }
}

// MARK: - Star button

/// The small star on each flight card. Tap to add or remove the flight
/// number from Favorites.
struct FavoriteStarButton: View {
    let flight: Flight
    @ObservedObject private var store = FavoritesStore.shared

    var body: some View {
        let isFavorite = store.isFavorite(flight)
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            store.toggle(flight)
        } label: {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.caption2.bold())
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.yellow.opacity(isFavorite ? 0.25 : 0.12))
                .foregroundColor(isFavorite ? .orange : .secondary)
                .clipShape(Capsule())
        }
        // Inside a List row a default-style Button would claim taps on the whole row.
        .buttonStyle(.borderless)
        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
    }
}
