//
//  FlightGlanceProvider.swift
//  Airwaytracker
//
//  Builds one up-to-date list of "flights you care about" (tracking, friends,
//  favorites) for the Apple Watch app and CarPlay, from the same synced data
//  the phone shows.
//

import Foundation
import Combine

@MainActor
final class FlightGlanceProvider: ObservableObject {
    static let shared = FlightGlanceProvider()

    @Published private(set) var snapshot: FlightGlanceSnapshot = .empty

    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let tracked = TrackedFlightsStore.shared
        let favorites = FavoritesStore.shared

        Publishers.CombineLatest4(
            tracked.$myFlights,
            tracked.$friendsFlights,
            favorites.$favorites,
            favorites.$todayStatus
        )
        // Live positions update often; one rebuild per second is plenty.
        .debounce(for: .seconds(1), scheduler: RunLoop.main)
        .sink { [weak self] mine, friends, favs, today in
            MainActor.assumeIsolated {
                self?.rebuild(mine: mine, friends: friends, favorites: favs, today: today)
            }
        }
        .store(in: &cancellables)
    }

    private func rebuild(
        mine: [TrackedFlightRecord],
        friends: [TrackedFlightRecord],
        favorites: [FavoriteFlight],
        today: [String: FavoriteBoardStatus]
    ) {
        var flights: [FlightGlance] = []
        flights += mine.map { Self.glance(from: $0, kind: .tracking) }
        flights += friends.map { Self.glance(from: $0, kind: .friend) }
        flights += favorites.map { favorite in
            let status = today[favorite.id]
            let other = LogbookAirports.code(forBoardCity: favorite.city) ?? "—"
            return FlightGlance(
                id: "fav-\(favorite.id)",
                kind: .favorite,
                flightLabel: favorite.displayFlightNumber,
                route: favorite.isArrival ? "\(other) → BGR" : "BGR → \(other)",
                city: favorite.city,
                isArrival: favorite.isArrival,
                scheduledTime: status?.time ?? favorite.usualTime,
                status: status?.status ?? "Not on today's board",
                progress: 0,
                eta: nil,
                gate: status?.gate,
                aircraftType: nil,
                tailNumber: nil,
                ownerName: nil,
                updatedAt: favorite.addedAt
            )
        }
        let next = FlightGlanceSnapshot(flights: flights, generatedAt: Date())
        if next.flights != snapshot.flights {
            snapshot = next
        }
    }

    private static func glance(from record: TrackedFlightRecord, kind: FlightGlance.Kind) -> FlightGlance {
        FlightGlance(
            id: "\(kind.rawValue)-\(record.ownerUid)-\(record.id)",
            kind: kind,
            flightLabel: record.displayFlightNumber,
            route: "\(record.originCode) → \(record.destinationCode)",
            city: record.city,
            isArrival: record.isArrival,
            scheduledTime: record.scheduledTime,
            status: record.status.isEmpty ? "Tracking" : record.status,
            progress: record.progress,
            eta: record.eta,
            gate: record.gate,
            aircraftType: record.aircraftType,
            tailNumber: record.tailNumber,
            ownerName: kind == .friend ? record.ownerName : nil,
            updatedAt: record.updatedAt
        )
    }
}
