//
//  WatchSyncManager.swift
//  Airwaytracker
//
//  Sends your tracked flights, friends' flights, favorites and ramp turns to the
//  Airwaytracker Apple Watch app. Uses WatchConnectivity's application
//  context, so the Watch always gets the latest list the next time it wakes,
//  even if it was out of range when things changed.
//

import Foundation
import Combine
import WatchConnectivity

final class WatchSyncManager: NSObject, WCSessionDelegate {
    static let shared = WatchSyncManager()

    private var cancellables: Set<AnyCancellable> = []
    private var latest: FlightGlanceSnapshot = .empty
    private var latestRamp: RampGlance = .empty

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

        FlightGlanceProvider.shared.$snapshot
            .removeDuplicates()
            .sink { [weak self] snapshot in
                self?.latest = snapshot
                self?.push()
            }
            .store(in: &cancellables)

        RampGlanceProvider.shared.$glance
            .removeDuplicates()
            .sink { [weak self] glance in
                self?.latestRamp = glance
                self?.push()
            }
            .store(in: &cancellables)
    }

    /// Both lists together: a new application context replaces the old one.
    private var payload: [String: Any] {
        var payload: [String: Any] = [:]
        payload[FlightGlanceSnapshot.storageKey] = latest.encoded()
        payload[RampGlance.storageKey] = latestRamp.encoded()
        return payload
    }

    private func push() {
        let session = WCSession.default
        guard
            session.activationState == .activated,
            session.isPaired,
            session.isWatchAppInstalled
        else { return }

        do {
            try session.updateApplicationContext(payload)
        } catch {
            print("⌚️ Watch sync failed: \(error.localizedDescription)")
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.push()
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
            self.push()
        }
    }

    /// The Watch app asks for a fresh list when it opens, or ends a turn.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                if let id = (message[RampGlance.offBlockKey] as? String).flatMap(UUID.init(uuidString:)) {
                    TurnaroundShared.finish(id: id)
                    TurnaroundStore.shared.reload()
                }
                RampGlanceProvider.shared.refresh()
            }
            replyHandler(self?.payload ?? [:])
        }
    }
}
