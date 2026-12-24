//
//  LogbookStore.swift
//  Airwaytracker
//
//  Your logbook, synced through Firestore at users/{uid}/logbook. Firestore's
//  offline cache keeps it readable and editable with no signal.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class LogbookStore: ObservableObject {
    static let shared = LogbookStore()

    @Published private(set) var entries: [LogbookEntry] = []
    @Published private(set) var isLoaded = false
    @Published var lastError: String?

    private var db: Firestore { Firestore.firestore() }
    private var uid: String?
    private var listener: ListenerRegistration?

    private init() {}

    var stats: LogbookStats { LogbookStats(entries: entries) }

    func start() {
        guard let user = Auth.auth().currentUser else {
            stop()
            return
        }
        if uid == user.uid { return }
        stop()
        uid = user.uid

        listener = db.collection("users").document(user.uid)
            .collection("logbook")
            .addSnapshotListener { [weak self] snapshot, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isLoaded = true
                    if let error {
                        self.lastError = "Couldn't load your logbook: \(error.localizedDescription)"
                        return
                    }
                    let items = snapshot?.documents.compactMap {
                        LogbookEntry(id: $0.documentID, data: $0.data())
                    } ?? []
                    self.entries = items.sorted { $0.date > $1.date }
                }
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
        uid = nil
        entries = []
        isLoaded = false
        lastError = nil
    }

    func contains(id: String) -> Bool {
        entries.contains { $0.id == id }
    }

    /// Add a new entry or save changes to an existing one.
    func save(_ entry: LogbookEntry) {
        guard let uid else {
            lastError = "Sign in to use the logbook."
            return
        }
        db.collection("users").document(uid)
            .collection("logbook").document(entry.id)
            .setData(entry.firestoreData) { [weak self] error in
                guard let error else { return }
                MainActor.assumeIsolated {
                    self?.lastError = "Couldn't save logbook entry: \(error.localizedDescription)"
                }
            }
    }

    func delete(_ entry: LogbookEntry) {
        guard let uid else { return }
        db.collection("users").document(uid)
            .collection("logbook").document(entry.id)
            .delete { [weak self] error in
                guard let error else { return }
                MainActor.assumeIsolated {
                    self?.lastError = "Couldn't delete logbook entry: \(error.localizedDescription)"
                }
            }
    }

    /// The whole logbook as a spreadsheet-friendly CSV.
    func csv() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        // The default is UTC, which put evening flights on the next day.
        formatter.timeZone = .current
        var lines = ["Date,Role,Flight,From,To,Aircraft,Tail,Gate,Minutes,Miles,Notes"]
        for e in entries {
            let fields: [String] = [
                formatter.string(from: e.date),
                e.role.title,
                e.displayFlightNumber,
                e.originCode,
                e.destinationCode,
                e.aircraftType,
                e.tailNumber,
                e.gate,
                e.durationMinutes.map(String.init) ?? "",
                e.distanceMiles.map { String(Int($0.rounded())) } ?? "",
                e.notes
            ]
            lines.append(fields.map(Self.csvEscape).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private static func csvEscape(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
