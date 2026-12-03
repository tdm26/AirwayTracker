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
        endTime: Date?,
        ramp: RampArrivalSnapshot? = nil
    ) -> Bool {
        guard #available(iOS 16.1, *) else { return false }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("⚠️ Live Activities are turned off for this app in Settings.")
            return false
        }
        lastSent = nil
        lastAlertedStage = ramp?.stage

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

            let state = makeState(
                status: status,
                progress: progress,
                eta: eta,
                startTime: startTime,
                endTime: endTime,
                ramp: ramp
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
    @MainActor private static var lastSent: (status: String, progress: Double, eta: Date?, rampKey: String?, at: Date)?
    /// Stage we last alerted for, so each step buzzes the Lock Screen once.
    @MainActor private static var lastAlertedStage: ArrivalStage?

    @MainActor
    static func update(
        status: String,
        progress: Double,
        eta: Date? = nil,
        startTime: Date? = nil,
        endTime: Date? = nil,
        ramp: RampArrivalSnapshot? = nil
    ) {
        guard #available(iOS 16.1, *) else { return }

        let now = Date()
        if let last = lastSent,
           last.status == status,
           last.rampKey == ramp?.updateKey,
           abs(last.progress - progress) < 0.01,
           abs((last.eta ?? .distantPast).timeIntervalSince(eta ?? .distantPast)) < 60,
           now.timeIntervalSince(last.at) < 30 {
            return
        }
        lastSent = (status, progress, eta, ramp?.updateKey, now)

        // Heads-up on the Lock Screen when the plane reaches a step the ramp crew acts on.
        var alert: AlertConfiguration?
        if let ramp, ramp.stage != lastAlertedStage {
            alert = alertConfiguration(for: ramp)
            lastAlertedStage = ramp.stage
        }

        let newState = makeState(
            status: status,
            progress: progress,
            eta: eta,
            startTime: startTime,
            endTime: endTime,
            ramp: ramp
        )

        Task {
            guard let activity = Activity<FlightAttributes>.activities.first else { return }
            let content = ActivityContent(state: newState, staleDate: nil)
            if let alert {
                await activity.update(content, alertConfiguration: alert)
            } else {
                await activity.update(content)
            }
        }
    }

    private static func makeState(
        status: String,
        progress: Double,
        eta: Date?,
        startTime: Date?,
        endTime: Date?,
        ramp: RampArrivalSnapshot?
    ) -> FlightAttributes.ContentState {
        var state = FlightAttributes.ContentState(
            status: status,
            progress: clamp(progress),
            eta: eta,
            startTime: startTime,
            endTime: endTime
        )
        if let ramp {
            state.stage = ramp.stage
            state.landingTime = ramp.landingTime
            state.gateTime = ramp.gateTime
            state.approachFrom = ramp.approachFrom
            state.runway = ramp.runway
            state.runwayConfirmed = ramp.runwayConfirmed
            state.liveGate = ramp.gate
            state.timeSource = ramp.source.rawValue
        }
        return state
    }

    private static func alertConfiguration(for ramp: RampArrivalSnapshot) -> AlertConfiguration? {
        let from = ramp.approachFrom.map { " from the \($0)" } ?? ""
        let runway = ramp.runway.map { ramp.runwayConfirmed ? ", runway \($0)" : ", likely runway \($0)" } ?? ""
        let body: String
        switch ramp.stage {
        case .approaching:
            body = "About \(RampArrivalPlanner.minutesText(until: ramp.landingTime, now: Date()) ?? "10m") out\(from)\(runway). \(ramp.gateLabel.capitalized) ~\(ramp.gateTime.map(RampArrivalPlanner.airportTime) ?? "soon")."
        case .finalApproach:
            body = "On final\(runway). Landing in about \(RampArrivalPlanner.minutesText(until: ramp.landingTime, now: Date()) ?? "1m")."
        case .landed:
            body = "Landed. Heading to \(ramp.gateLabel)."
        case .atGate:
            body = "At \(ramp.gateLabel)."
        default:
            return nil
        }
        return AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: ramp.stage.title),
            body: LocalizedStringResource(stringLiteral: body),
            sound: .default
        )
    }

    @MainActor
    static func stop() {
        guard #available(iOS 16.1, *) else { return }
        lastSent = nil
        lastAlertedStage = nil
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
