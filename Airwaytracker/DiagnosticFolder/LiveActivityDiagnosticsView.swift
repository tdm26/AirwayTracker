//
//  LiveActivityDiagnosticsView.swift
//  Airwaytracker
//
//  Created by CodeU on 1/28/26.
//

import SwiftUI
import ActivityKit

@MainActor
final class LiveActivityDiagnosticsModel: ObservableObject {
    @Published var log: [String] = []
    @Published var areActivitiesEnabled: Bool? = nil
    @Published var activitiesCount: Int = 0
    @Published var lastError: String? = nil

    func refresh() {
        lastError = nil
        activitiesCount = Activity<FlightAttributes>.activities.count

        if #available(iOS 16.1, *) {
            let auth = ActivityAuthorizationInfo()
            areActivitiesEnabled = auth.areActivitiesEnabled
            add("Refresh: areActivitiesEnabled=\(auth.areActivitiesEnabled), running=\(activitiesCount)")
        } else {
            areActivitiesEnabled = nil
            add("Refresh: iOS < 16.1 (Live Activities not available)")
        }
    }

    func startTestActivity() {
        lastError = nil

        guard #available(iOS 16.1, *) else {
            lastError = "Live Activities require iOS 16.1+"
            add("Start failed: \(lastError!)")
            return
        }

        let auth = ActivityAuthorizationInfo()
        guard auth.areActivitiesEnabled else {
            lastError = "Live Activities are disabled for this device/app in Settings."
            add("Start blocked: \(lastError!)")
            return
        }

        // Optional: avoid duplicates while testing
        if Activity<FlightAttributes>.activities.isEmpty == false {
            add("Start skipped: Activity already running")
            refresh()
            return
        }
        enum FlightPhase: String, Codable, Hashable {
            case arrival
            case departure
        }
        let attributes = FlightAttributes(
            id: "AA123_2026-01-28",          // internal unique id
            flightNumber: "AA 123",          // display-friendly
            origin: "BGR",
            destination: "JFK",
            originFullName: "Bangor, ME",
            phase: .departure,
            gate: "A3",
            aircraftType: "E175",
            tailNumber: "N123AA"
        )

        // ✅ These make the widget update while app is closed:
        let now = Date()
        let eta = now.addingTimeInterval(30 * 60)         // arrives 30 minutes from now
        let start = now.addingTimeInterval(-60 * 60)      // started 60 minutes ago
        let end = eta

        let state = FlightAttributes.ContentState(
            status: "En route",
            progress: 0.35,   // fallback only; widget should use time-based UI
            eta: eta,
            startTime: start,
            endTime: end
        )

        // ✅ Mark stale a bit after arrival
        let content = ActivityContent(state: state, staleDate: eta.addingTimeInterval(30 * 60))

        do {
            _ = try Activity<FlightAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            add("✅ Activity requested successfully (ETA countdown should tick)")
            refresh()
        } catch {
            lastError = error.localizedDescription
            add("❌ Request error: \(error.localizedDescription)")
            refresh()
        }
    }

    func endAll() {
        Task {
            var ended = 0
            for activity in Activity<FlightAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
                ended += 1
            }
            add("Ended \(ended) activities")
            await MainActor.run { self.refresh() }
        }
    }

    private func add(_ message: String) {
        let ts = ISO8601DateFormatter().string(from: Date())
        log.insert("[\(ts)] \(message)", at: 0)
    }
}

struct LiveActivityDiagnosticsView: View {
    @StateObject private var model = LiveActivityDiagnosticsModel()

    var body: some View {
        List {
            Section("Status") {
                HStack {
                    Text("Live Activities Enabled")
                    Spacer()
                    Text(enabledText(model.areActivitiesEnabled))
                        .foregroundStyle(model.areActivitiesEnabled == true ? .green : .red)
                }

                HStack {
                    Text("Running Activities")
                    Spacer()
                    Text("\(model.activitiesCount)")
                }

                if let err = model.lastError {
                    Text("Last Error: \(err)")
                        .foregroundStyle(.red)
                }
            }

            Section("Actions") {
                Button("Refresh") { model.refresh() }
                Button("Start Test Live Activity") { model.startTestActivity() }
                Button("End All Live Activities") { model.endAll() }
                    .foregroundStyle(.red)
            }

            Section("Log") {
                ForEach(model.log, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Live Activity Debug")
        .onAppear { model.refresh() }
    }

    private func enabledText(_ v: Bool?) -> String {
        switch v {
        case .some(true): return "YES"
        case .some(false): return "NO"
        case .none: return "N/A"
        }
    }
}
