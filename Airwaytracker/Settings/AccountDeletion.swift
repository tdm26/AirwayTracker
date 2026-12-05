//
//  AccountDeletion.swift
//  Airwaytracker
//
//  Apple requires that "Delete Account" removes the account's data too, not
//  only the sign-in. This deletes everything the app saved for the user in
//  Firestore, then the Firebase account itself.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore

enum AccountDeletion {

    enum DeletionError: LocalizedError {
        case notSignedIn

        var errorDescription: String? {
            "You're not signed in."
        }
    }

    /// Re-checks the password (Firebase needs a recent sign-in to delete an
    /// account), deletes the user's saved data, then deletes the account.
    @MainActor
    static func deleteAccount(password: String) async throws {
        guard let user = Auth.auth().currentUser, let email = user.email else {
            throw DeletionError.notSignedIn
        }

        let credential = EmailAuthProvider.credential(withEmail: email, password: password)
        _ = try await user.reauthenticate(with: credential)

        TrackedFlightsStore.shared.stop()
        FavoritesStore.shared.stop()
        LogbookStore.shared.stop()
        await deleteUserData(uid: user.uid)
        try await user.delete()
    }

    /// Best effort: a piece that fails is logged and the rest still goes.
    private static func deleteUserData(uid: String) async {
        let db = Firestore.firestore()
        let userRef = db.collection("users").document(uid)

        // People this user follows: remove this user from their follower lists.
        if let following = try? await userRef.collection("following").getDocuments() {
            for doc in following.documents {
                try? await db.collection("users").document(doc.documentID)
                    .collection("followers").document(uid).delete()
            }
        }

        for name in ["trackedFlights", "favorites", "logbook", "flashcards", "following", "followers"] {
            do {
                let snapshot = try await userRef.collection(name).getDocuments()
                for doc in snapshot.documents {
                    try await doc.reference.delete()
                }
            } catch {
                CrashReporting.record(error, context: "Delete account: \(name)")
            }
        }

        // The share code points at this user; free it up.
        if let profile = try? await userRef.getDocument(),
           let code = profile.data()?["shareCode"] as? String, !code.isEmpty {
            try? await db.collection("shareCodes").document(code).delete()
        }

        do {
            try await userRef.delete()
        } catch {
            CrashReporting.record(error, context: "Delete account: profile")
        }
    }
}
