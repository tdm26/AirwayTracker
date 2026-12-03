//
//  FlightLiveActivityManager.swift
//  Airwaytracker
//
//  Created by CodeU on 1/28/26.
//

import Foundation
import ActivityKit

enum FlightLiveActivityManager {

    /// Starts tracking a flight. Returns `false` when Live Activities are unavailable
    /// or turned off, so callers don't show a "Tracking" state that never started.
    @MainActor
    @discardableResult
    static func start(
        id: String,
        flightNumber: String,
        origin: String,
        destination: String,
        originFullName: String,
        phase: FlightPhase,
        gate: String?,
        aircraftType: String?,
        tailNumber: String?,
        status: String,
        progress: Double,
        eta: Date?,
        startTime: Date?,
        endTime: Date?
    ) -> Bool {
        guard #available(iOS 16.1, *) else { return false }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("⚠️ Live Activities are turned off for this app in Settings.")
            return false
        }
        lastSent = nil

        Task {
            // Single-flight tracking: end any existing activities (and drop them
            // from the synced list, so other devices don't show them as tracked).
            for act in Activity<FlightAttributes>.activities {
                if act.attributes.id != id {
                    TrackedFlightsStore.shared.untrack(id: act.attributes.id)
                }
                await act.end(nil, dismissalPolicy: .immediate)
            }

            let attributes = FlightAttributes(
                id: id,
                flightNumber: flightNumber,
                origin: origin,
                destination: destination,
                originFullName: originFullName,
                phase: phase,
                gate: gate,
                aircraftType: aircraftType,
                tailNumber: tailNumber
            )

            let state = FlightAttributes.ContentState(
                status: status,
                progress: clamp(progress),
                eta: eta,
                startTime: startTime,
                endTime: endTime
            )

            let content = ActivityContent(state: state, staleDate: nil)

            do {
                let activity = try Activity<FlightAttributes>.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )

                Task {
                    for await newState in activity.activityStateUpdates {
                        if newState == .ended || newState == .dismissed {
                            NotificationCenter.default.post(name: .liveActivityStateChanged, object: nil)
                            break
                        }
                    }
                }

                NotificationCenter.default.post(name: .liveActivityStateChanged, object: nil)
                print("✅ Live Activity started for \(flightNumber) [\(id)]")
            } catch {
                print("❌ Failed to start Live Activity:", error.localizedDescription)
                NotificationCenter.default.post(name: .liveActivityStateChanged, object: nil)
            }
        }
        return true
    }

    /// Last state sent, so we don't flood ActivityKit now that the live position
    /// refreshes every second.
    @MainActor private static var lastSent: (status: String, progress: Double, eta: Date?, at: Date)?

    @MainActor
    static func update(status: String, progress: Double, eta: Date? = nil, startTime: Date? = nil, endTime: Date? = nil) {
        guard #available(iOS 16.1, *) else { return }

        let now = Date()
        if let last = lastSent,
           last.status == status,
           abs(last.progress - progress) < 0.01,
           abs((last.eta ?? .distantPast).timeIntervalSince(eta ?? .distantPast)) < 60,
           now.timeIntervalSince(last.at) < 30 {
            return
        }
        lastSent = (status, progress, eta, now)

        Task {
            guard let activity = Activity<FlightAttributes>.activities.first else { return }

            let newState = FlightAttributes.ContentState(
                status: status,
                progress: clamp(progress),
                eta: eta,
                startTime: startTime,
                endTime: endTime
            )

            await activity.update(ActivityContent(state: newState, staleDate: nil))
        }
    }

    @MainActor
    static func stop() {
        guard #available(iOS 16.1, *) else { return }
        lastSent = nil
        Task {
            for act in Activity<FlightAttributes>.activities {
                await act.end(nil, dismissalPolicy: .immediate)
            }
            NotificationCenter.default.post(name: .liveActivityStateChanged, object: nil)
        }
    }

    static func isTracking(id: String) -> Bool {
        guard #available(iOS 16.1, *) else { return false }
        return Activity<FlightAttributes>.activities.contains { $0.attributes.id == id }
    }

    private static func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
}
