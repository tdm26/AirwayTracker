//
//  WatchSyncManager.swift
//  Airwaytracker
//
//  Sends your tracked flights, friends' flights and favorites to the
//  Airwaytracker Apple Watch app. Uses WatchConnectivity's application
//  context, so the Watch always gets the latest list the next time it wakes,
//  even if it was out of range when things changed.
//

import Foundation
import Combine
import WatchConnectivity

final class WatchSyncManager: NSObject, WCSessionDelegate {
    static let shared = WatchSyncManager()

    private var cancellable: AnyCancellable?
    private var latest: FlightGlanceSnapshot = .empty

    private override init() {
        super.init()
    }

    /// Call once at launch (after Firebase is configured).
    @MainActor
    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()

        cancellable = FlightGlanceProvider.shared.$snapshot
            .removeDuplicates()
            .sink { [weak self] snapshot in
                self?.latest = snapshot
                self?.push(snapshot)
            }
    }

    private func push(_ snapshot: FlightGlanceSnapshot) {
        let session = WCSession.default
        guard
            session.activationState == .activated,
            session.isPaired,
            session.isWatchAppInstalled,
            let data = snapshot.encoded()
        else { return }

        do {
            try session.updateApplicationContext([FlightGlanceSnapshot.storageKey: data])
        } catch {
            print("⌚️ Watch sync failed: \(error.localizedDescription)")
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.push(self.latest)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Switched to a different Apple Watch: reconnect.
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.push(self.latest)
        }
    }

    /// The Watch app asks for a fresh list when it opens.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        DispatchQueue.main.async { [weak self] in
            let data = self?.latest.encoded() ?? Data()
            replyHandler([FlightGlanceSnapshot.storageKey: data])
        }
    }
}
