//
//  TrackedFlightsStore.swift
//  Airwaytracker
//
//  Keeps tracked flights in sync through Firestore:
//  • Every flight you track is saved under users/{uid}/trackedFlights, so it shows
//    up on your other devices and keeps its latest status/position.
//  • You can share a short code. Anyone who enters it can follow the flights you
//    track (read-only). Changing your code removes everyone who followed you.
//
//  Firestore layout (see firestore.rules in the repo root):
//    users/{uid}                         { shareCode }
//    users/{uid}/trackedFlights/{id}     TrackedFlightRecord
//    users/{uid}/followers/{followerUid} { name, code, createdAt }
//    users/{uid}/following/{ownerUid}    { name, code, createdAt }
//    shareCodes/{code}                   { uid, name, createdAt }
//

import Foundation
import UIKit
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class TrackedFlightsStore: ObservableObject {
    static let shared = TrackedFlightsStore()

    @Published private(set) var myFlights: [TrackedFlightRecord] = []
    @Published private(set) var friendsFlights: [TrackedFlightRecord] = []
    @Published private(set) var following: [FollowedUser] = []
    @Published private(set) var followers: [Follower] = []
    @Published private(set) var shareCode: String?
    /// Friends whose code was changed or who removed us; their flights are hidden.
    @Published private(set) var unavailableFriends: Set<String> = []
    @Published private(set) var isWorking = false
    @Published var lastError: String?

    // Firestore is looked up lazily so nothing touches Firebase before
    // FirebaseApp.configure() has run in the app delegate.
    private var db: Firestore { Firestore.firestore() }

    private var uid: String?
    private var myFlightsListener: ListenerRegistration?
    private var followingListener: ListenerRegistration?
    private var followersListener: ListenerRegistration?
    private var profileListener: ListenerRegistration?
    private var friendListeners: [String: ListenerRegistration] = [:]
    private var friendFlightsByOwner: [String: [TrackedFlightRecord]] = [:]

    /// Live updates are throttled per flight so a moving aircraft doesn't write
    /// to Firestore every second.
    private var lastLiveWrite: [String: (at: Date, status: String)] = [:]
    private let liveWriteInterval: TimeInterval = 30

    private init() {}

    // MARK: - Lifecycle

    /// Start listening for the signed-in user. Safe to call repeatedly.
    func start() {
        guard let user = Auth.auth().currentUser else {
            stop()
            return
        }
        if uid == user.uid { return }
        stop()
        uid = user.uid

        let userRef = db.collection("users").document(user.uid)

        myFlightsListener = userRef.collection("trackedFlights")
            .addSnapshotListener { [weak self] snapshot, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let error {
                        self.lastError = "Couldn't sync your flights: \(error.localizedDescription)"
                        return
                    }
                    let records = snapshot?.documents.compactMap {
                        TrackedFlightRecord(id: $0.documentID, data: $0.data())
                    } ?? []
                    self.myFlights = Self.sorted(records.filter { !$0.isExpired })
                }
            }

        profileListener = userRef.addSnapshotListener { [weak self] snapshot, _ in
            MainActor.assumeIsolated {
                self?.shareCode = snapshot?.data()?["shareCode"] as? String
            }
        }

        followersListener = userRef.collection("followers")
            .addSnapshotListener { [weak self] snapshot, _ in
                MainActor.assumeIsolated {
                    self?.followers = snapshot?.documents.map {
                        Follower(id: $0.documentID, name: $0.data()["name"] as? String ?? "Someone")
                    } ?? []
                }
            }

        followingListener = userRef.collection("following")
            .addSnapshotListener { [weak self] snapshot, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let people = snapshot?.documents.map {
                        FollowedUser(
                            id: $0.documentID,
                            name: $0.data()["name"] as? String ?? "Someone",
                            code: $0.data()["code"] as? String ?? ""
                        )
                    } ?? []
                    self.following = people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                    self.syncFriendListeners(with: Set(people.map(\.id)))
                }
            }
    }

    /// Stop listening and forget everything (sign-out).
    func stop() {
        myFlightsListener?.remove()
        followingListener?.remove()
        followersListener?.remove()
        profileListener?.remove()
        friendListeners.values.forEach { $0.remove() }
        myFlightsListener = nil
        followingListener = nil
        followersListener = nil
        profileListener = nil
        friendListeners = [:]
        friendFlightsByOwner = [:]
        lastLiveWrite = [:]
        uid = nil
        myFlights = []
        friendsFlights = []
        following = []
        followers = []
        shareCode = nil
        unavailableFriends = []
        lastError = nil
    }

    // MARK: - Your tracked flights

    var currentUserName: String {
        let user = Auth.auth().currentUser
        if let name = user?.displayName, !name.isEmpty { return name }
        if let email = user?.email, let prefix = email.split(separator: "@").first { return String(prefix) }
        return "Traveler"
    }

    func isTrackedOnAnyDevice(id: String) -> Bool {
        myFlights.contains { $0.id == id }
    }

    /// Save (or replace) a flight you started tracking.
    func track(_ record: TrackedFlightRecord) {
        guard let uid else { return }
        var record = record
        record.ownerUid = uid
        record.ownerName = currentUserName
        lastLiveWrite[record.id] = (Date(), record.status)

        db.collection("users").document(uid)
            .collection("trackedFlights").document(record.id)
            .setData(record.firestoreData) { [weak self] error in
                guard let error else { return }
                MainActor.assumeIsolated {
                    self?.lastError = "Couldn't save tracked flight: \(error.localizedDescription)"
                }
            }
    }

    /// Push the latest status/position for a flight this device is tracking.
    /// Writes at most every 30 s per flight, or right away when the status text changes.
    func updateLive(
        id: String,
        status: String,
        progress: Double,
        eta: Date?,
        aircraft: Aircraft?
    ) {
        guard let uid else { return }

        let now = Date()
        if let last = lastLiveWrite[id],
           last.status == status,
           now.timeIntervalSince(last.at) < liveWriteInterval {
            return
        }
        lastLiveWrite[id] = (now, status)

        var data: [String: Any] = [
            "status": status,
            "progress": min(max(progress, 0), 1),
            "deviceName": UIDevice.current.name,
            "updatedAt": FieldValue.serverTimestamp()
        ]
        data["eta"] = firestoreValue(eta.map { Timestamp(date: $0) })
        if let aircraft {
            let position = aircraft.realCoordinate ?? aircraft.coordinate
            data["latitude"] = position.latitude
            data["longitude"] = position.longitude
            data["altitudeFeet"] = firestoreValue(aircraft.altitude.map { $0 * 3.28084 })
            data["speedKnots"] = firestoreValue(aircraft.speedKnots)
            data["liveSources"] = aircraft.confirmingSources.isEmpty ? [aircraft.source] : aircraft.confirmingSources
            if let tail = aircraft.registration { data["tailNumber"] = tail }
        }

        // updateData (not setData) so a flight that was un-tracked on another
        // device isn't brought back as a half-empty record; "not found" is ignored.
        db.collection("users").document(uid)
            .collection("trackedFlights").document(id)
            .updateData(data) { _ in }
    }

    /// Remove a flight you stopped tracking (from any device).
    func untrack(id: String) {
        guard let uid else { return }
        lastLiveWrite[id] = nil
        myFlights.removeAll { $0.id == id }
        db.collection("users").document(uid)
            .collection("trackedFlights").document(id)
            .delete { [weak self] error in
                guard let error else { return }
                MainActor.assumeIsolated {
                    self?.lastError = "Couldn't remove tracked flight: \(error.localizedDescription)"
                }
            }
    }

    // MARK: - Sharing

    /// Make sure this user has a share code, creating one if needed.
    func ensureShareCode() async {
        guard let uid, shareCode == nil else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            let profile = try await db.collection("users").document(uid).getDocument()
            if let existing = profile.data()?["shareCode"] as? String, !existing.isEmpty {
                shareCode = existing
                return
            }
            shareCode = try await createShareCode(for: uid)
        } catch {
            lastError = "Couldn't create a share code: \(error.localizedDescription)"
        }
    }

    /// New code; everyone who followed the old one loses access.
    func regenerateShareCode() async {
        guard let uid else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            if let old = shareCode {
                try? await db.collection("shareCodes").document(old).delete()
            }
            let followerDocs = try await db.collection("users").document(uid)
                .collection("followers").getDocuments()
            for doc in followerDocs.documents {
                try? await doc.reference.delete()
            }
            shareCode = try await createShareCode(for: uid)
        } catch {
            lastError = "Couldn't change your share code: \(error.localizedDescription)"
        }
    }

    /// Follow someone using the code they gave you. Returns true on success.
    @discardableResult
    func follow(code rawCode: String) async -> Bool {
        guard let uid else { return false }
        let code = Self.normalizeCode(rawCode)
        guard code.count == Self.codeLength else {
            lastError = "Share codes are \(Self.codeLength) letters and numbers."
            return false
        }

        isWorking = true
        defer { isWorking = false }

        do {
            let codeDoc = try await db.collection("shareCodes").document(code).getDocument()
            guard let ownerUid = codeDoc.data()?["uid"] as? String else {
                lastError = "No one is using that code. Check it and try again."
                return false
            }
            guard ownerUid != uid else {
                lastError = "That's your own code."
                return false
            }
            let ownerName = codeDoc.data()?["name"] as? String ?? "Friend"

            let batch = db.batch()
            batch.setData(
                ["name": currentUserName, "code": code, "createdAt": FieldValue.serverTimestamp()],
                forDocument: db.collection("users").document(ownerUid).collection("followers").document(uid)
            )
            batch.setData(
                ["name": ownerName, "code": code, "createdAt": FieldValue.serverTimestamp()],
                forDocument: db.collection("users").document(uid).collection("following").document(ownerUid)
            )
            try await batch.commit()
            unavailableFriends.remove(ownerUid)
            lastError = nil
            return true
        } catch {
            lastError = "Couldn't follow that code: \(error.localizedDescription)"
            return false
        }
    }

    func unfollow(_ person: FollowedUser) async {
        guard let uid else { return }
        try? await db.collection("users").document(uid).collection("following").document(person.id).delete()
        // May fail if they already revoked us; that's fine.
        try? await db.collection("users").document(person.id).collection("followers").document(uid).delete()
        unavailableFriends.remove(person.id)
    }

    func removeFollower(_ follower: Follower) async {
        guard let uid else { return }
        do {
            try await db.collection("users").document(uid).collection("followers").document(follower.id).delete()
        } catch {
            lastError = "Couldn't remove \(follower.name): \(error.localizedDescription)"
        }
    }

    // MARK: - Private

    private static let codeLength = 6
    // No 0/O/1/I/L so codes are easy to read out loud.
    private static let codeAlphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    static func normalizeCode(_ raw: String) -> String {
        raw.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    private func createShareCode(for uid: String) async throws -> String {
        for _ in 0..<5 {
            let code = String((0..<Self.codeLength).map { _ in Self.codeAlphabet.randomElement()! })
            let ref = db.collection("shareCodes").document(code)
            let existing = try await ref.getDocument()
            if existing.exists { continue }

            try await ref.setData([
                "uid": uid,
                "name": currentUserName,
                "createdAt": FieldValue.serverTimestamp()
            ])
            try await db.collection("users").document(uid).setData(["shareCode": code], merge: true)
            return code
        }
        throw NSError(domain: "TrackedFlightsStore", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Couldn't find a free code. Try again."
        ])
    }

    private func syncFriendListeners(with ownerIDs: Set<String>) {
        // Drop friends we no longer follow.
        for (owner, listener) in friendListeners where !ownerIDs.contains(owner) {
            listener.remove()
            friendListeners[owner] = nil
            friendFlightsByOwner[owner] = nil
            unavailableFriends.remove(owner)
        }

        // Listen to new ones.
        for owner in ownerIDs where friendListeners[owner] == nil {
            friendListeners[owner] = db.collection("users").document(owner)
                .collection("trackedFlights")
                .addSnapshotListener { [weak self] snapshot, error in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if error != nil {
                            // Usually permission denied: they changed their code or removed us.
                            self.unavailableFriends.insert(owner)
                            self.friendFlightsByOwner[owner] = nil
                        } else {
                            self.unavailableFriends.remove(owner)
                            self.friendFlightsByOwner[owner] = snapshot?.documents.compactMap {
                                TrackedFlightRecord(id: $0.documentID, data: $0.data())
                            }.filter { !$0.isExpired } ?? []
                        }
                        self.friendsFlights = Self.sorted(self.friendFlightsByOwner.values.flatMap { $0 })
                    }
                }
        }

        friendsFlights = Self.sorted(friendFlightsByOwner.values.flatMap { $0 })
    }

    private static func sorted(_ records: [TrackedFlightRecord]) -> [TrackedFlightRecord] {
        records.sorted { lhs, rhs in
            let l = lhs.eta ?? lhs.flightDate
            let r = rhs.eta ?? rhs.flightDate
            return l < r
        }
    }
}
