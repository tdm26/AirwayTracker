//
//  WatchFlightsModel.swift
//  AirwaytrackerWatch
//
//  Receives the flight list from the iPhone over WatchConnectivity.
//

import Foundation
import WatchConnectivity

final class WatchFlightsModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var snapshot: FlightGlanceSnapshot
    @Published private(set) var ramp: RampGlance
    @Published private(set) var isRefreshing = false
    @Published private(set) var phoneUnreachable = false

    override init() {
        let saved = FlightGlanceSnapshot.decode(UserDefaults.standard.data(forKey: FlightGlanceSnapshot.storageKey))
        snapshot = saved ?? .empty
        ramp = RampGlance.decode(UserDefaults.standard.data(forKey: RampGlance.storageKey)) ?? .empty
        super.init()

        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    /// Ask the iPhone for the newest list (when it's nearby).
    func refresh() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        // Whatever the phone last sent, even while it's out of reach.
        apply(session.receivedApplicationContext)

        guard session.isReachable else {
            phoneUnreachable = true
            return
        }
        send(["request": "flights"])
    }

    /// End a turn on the iPhone. The reply brings the new list, so a turn only
    /// disappears here once the iPhone has really saved it.
    func offBlock(_ turn: RampGlance.Turn) {
        guard WCSession.default.isReachable else {
            phoneUnreachable = true
            return
        }
        send([RampGlance.offBlockKey: turn.id.uuidString])
    }

    private func send(_ message: [String: Any]) {
        phoneUnreachable = false
        isRefreshing = true
        WCSession.default.sendMessage(message, replyHandler: { [weak self] reply in
            DispatchQueue.main.async {
                self?.isRefreshing = false
                self?.apply(reply)
            }
        }, errorHandler: { [weak self] _ in
            DispatchQueue.main.async {
                self?.isRefreshing = false
                self?.phoneUnreachable = true
            }
        })
    }

    private func apply(_ payload: [String: Any]) {
        if let data = payload[RampGlance.storageKey] as? Data,
           let next = RampGlance.decode(data),
           next.generatedAt >= ramp.generatedAt {
            ramp = next
            UserDefaults.standard.set(data, forKey: RampGlance.storageKey)
        }
        guard
            let data = payload[FlightGlanceSnapshot.storageKey] as? Data,
            let next = FlightGlanceSnapshot.decode(data)
        else { return }
        // Ignore anything older than what's already shown.
        guard next.generatedAt >= snapshot.generatedAt else { return }
        snapshot = next
        UserDefaults.standard.set(data, forKey: FlightGlanceSnapshot.storageKey)
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            self?.refresh()
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.apply(applicationContext)
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            if session.isReachable { self?.refresh() }
        }
    }
}
