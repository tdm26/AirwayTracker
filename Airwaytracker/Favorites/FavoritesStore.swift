//
//  FavoritesStore.swift
//  Airwaytracker
//
//  Your starred flights, synced through Firestore at users/{uid}/favorites.
//  Firestore keeps an offline copy, so favorites still show with no signal and
//  changes made offline upload when the phone reconnects.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published private(set) var favorites: [FavoriteFlight] = []
    /// Today's board status for each favorite, by favorite id. Filled in when a
    /// screen that loads the Bangor board passes it in with `ingest(_:)`.
    @Published private(set) var todayStatus: [String: FavoriteBoardStatus] = [:]
    @Published var lastError: String?

    private var db: Firestore { Firestore.firestore() }
    private var uid: String?
    private var listener: ListenerRegistration?

    private static let airportCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }()

    private init() {}

    // MARK: Lifecycle

    /// Start listening for the signed-in user. Safe to call repeatedly.
    func start() {
        guard let user = Auth.auth().currentUser else {
            stop()
            return
        }
        if uid == user.uid { return }
        stop()
        uid = user.uid

        listener = db.collection("users").document(user.uid)
            .collection("favorites")
            .addSnapshotListener { [weak self] snapshot, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let error {
                        self.lastError = "Couldn't load your favorites: \(error.localizedDescription)"
                        return
                    }
                    let items = snapshot?.documents.compactMap {
                        FavoriteFlight(id: $0.documentID, data: $0.data())
                    } ?? []
                    self.favorites = items.sorted { $0.addedAt > $1.addedAt }
                }
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
        uid = nil
        favorites = []
        todayStatus = [:]
        lastError = nil
    }

    // MARK: Favorites

    func isFavorite(_ flight: Flight) -> Bool {
        favorites.contains { $0.matches(flight) }
    }

    func toggle(_ flight: Flight) {
        if let existing = favorites.first(where: { $0.matches(flight) }) {
            remove(existing)
        } else {
            add(FavoriteFlight(flight: flight))
        }
    }

    func add(_ favorite: FavoriteFlight) {
        guard let uid else {
            lastError = "Sign in to save favorites."
            return
        }
        db.collection("users").document(uid)
            .collection("favorites").document(favorite.id)
            .setData(favorite.firestoreData) { [weak self] error in
                guard let error else { return }
                MainActor.assumeIsolated {
                    self?.lastError = "Couldn't save favorite: \(error.localizedDescription)"
                }
            }
    }

    func remove(_ favorite: FavoriteFlight) {
        guard let uid else { return }
        db.collection("users").document(uid)
            .collection("favorites").document(favorite.id)
            .delete { [weak self] error in
                guard let error else { return }
                MainActor.assumeIsolated {
                    self?.lastError = "Couldn't remove favorite: \(error.localizedDescription)"
                }
            }
    }

    // MARK: Today's status

    /// Look up today's row for each favorite on a freshly loaded board.
    func ingest(_ fetcher: FlightFetcher) {
        let today = fetcher.arrivals.filter { Self.airportCalendar.isDateInToday($0.date) }
            + fetcher.departures.filter { Self.airportCalendar.isDateInToday($0.date) }
        guard !today.isEmpty else {
            // No flights loaded for today: keep what we have, unless it's
            // yesterday's, which would show last night's "Landed" as today.
            let current = todayStatus.filter { Self.airportCalendar.isDateInToday($0.value.date) }
            if current != todayStatus { todayStatus = current }
            return
        }

        var result: [String: FavoriteBoardStatus] = [:]
        for favorite in favorites {
            guard let flight = today.first(where: { favorite.matches($0) }) else { continue }
            let rawGate = flight.isArrival ? (fetcher.gateForArrival(flight) ?? "") : flight.bagOrGate
            let gate = rawGate.trimmingCharacters(in: .whitespacesAndNewlines)
            let remarks = flight.remarks.trimmingCharacters(in: .whitespacesAndNewlines)
            // Also true when only the airline, not the board, says so.
            let isCancelled = FlightRowViewModel(flight: flight).isCancelled
            result[favorite.id] = FavoriteBoardStatus(
                time: flight.time,
                status: isCancelled ? "CANCELLED" : remarks.isEmpty ? "Scheduled" : remarks,
                gate: (gate.isEmpty || gate == "-") ? nil : gate,
                date: flight.date,
                isCancelled: isCancelled
            )
        }
        if result != todayStatus {
            todayStatus = result
        }
    }
}
