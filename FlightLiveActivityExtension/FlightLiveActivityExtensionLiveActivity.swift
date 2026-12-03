


import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - Chips
private struct InfoChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.08))
            .clipShape(Capsule())
    }
}

// MARK: - Helpers

/// Strip countdown phrases from status so the widget doesn't freeze on a static string.
/// We always render the real ticking timer using `timerInterval`.
private func cleanedStatus(_ status: String) -> String {
    let s = status.trimmingCharacters(in: .whitespacesAndNewlines)
    let up = s.uppercased()

    // If your app is sending "Arrives in 2:04:02" or "Departs in 0:12:55"
    // it will freeze as a string. Replace with a stable label.
    if up.contains("ARRIVING IN") { return "Tracking" }
    if up.contains("DEPARTS IN") { return "Scheduled" }

    return s
}

private func timeProgress(now: Date, start: Date?, end: Date?) -> Double? {
    guard let s = start, let e = end, e > s else { return nil }
    if now <= s { return 0 }
    if now >= e { return 1 }
    return now.timeIntervalSince(s) / e.timeIntervalSince(s)
}

private func isTerminalStatus(_ status: String) -> Bool {
    let s = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    return s.contains("LANDED")
        || s.contains("ARRIVED")
        || s.contains("DEPARTED")
        || s.contains("CANCEL")
}

private func statusColor(_ status: String) -> Color {
    let s = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if s.contains("LANDED") || s.contains("ARRIVED") { return .green }
    if s.contains("DEPARTED") { return .blue }
    if s.contains("FINAL") || s.contains("ARRIVING") { return .blue }
    if s.contains("DELAY") { return .orange }
    if s.contains("CANCEL") { return .red }
    return .secondary
}

private func phaseLabel(_ phase: FlightPhase) -> String {
    switch phase {
    case .arrival: return "Arrives in"
    case .departure: return "Departs in"
    }
}

// MARK: - Your custom cyan progress bar
private struct WidgetProgressBar: View {
    let progress: Double
    private var clamped: Double { min(max(progress, 0), 1) }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.black.opacity(0.18))

            Capsule()
                .fill(Color.cyan)
                .mask(
                    GeometryReader { geo in
                        Rectangle()
                            .frame(width: max(10, geo.size.width * clamped))
                    }
                )

            Capsule()
                .fill(Color.white.opacity(0.18))
                .padding(.vertical, 2)
                .mask(
                    GeometryReader { geo in
                        Rectangle()
                            .frame(width: max(10, geo.size.width * clamped))
                    }
                )
        }
        .frame(height: 12)
    }
}

/// Live Activities are rendered as snapshots: a TimelineView does not keep
/// re-rendering on the Lock Screen, so a bar computed from `now` freezes until
/// the app pushes an update (which stops once the app is in the background).
/// When we know the flight window, let the system animate the bar instead.
private struct LiveProgressBar: View {
    let state: FlightAttributes.ContentState

    var body: some View {
        if !isTerminalStatus(state.status),
           let start = state.startTime,
           let end = state.endTime,
           end > start {
            ProgressView(timerInterval: start...end, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(.cyan)
        } else {
            WidgetProgressBar(progress: isTerminalStatus(state.status) ? 1.0 : state.progress)
        }
    }
}

struct FlightLiveActivityExtensionLiveActivity: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightAttributes.self) { context in

            // ✅ 1-second refresh so countdown looks smooth and never "sticks"
            TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                let now = timeline.date

                // ✅ Always show a real ticking countdown when eta exists and is in the future
                let showTimerLine: Bool = {
                    guard !isTerminalStatus(context.state.status) else { return false }
                    guard let eta = context.state.eta else { return false }
                    return eta > now
                }()

                VStack(alignment: .leading, spacing: 10) {

                    // Header row: Flight + chips + route
                    HStack(spacing: 8) {
                        Text(context.attributes.flightNumber)
                            .font(.headline.bold())

                        if let type = context.attributes.aircraftType, !type.isEmpty {
                            InfoChip(text: type)
                        }
                        if let tail = context.attributes.tailNumber, !tail.isEmpty {
                            InfoChip(text: tail)
                        }
                        if let gate = context.attributes.gate, !gate.isEmpty {
                            InfoChip(text: "Gate \(gate)")
                        }

                        Spacer()

                        Text("\(context.attributes.origin) → \(context.attributes.destination)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }

                    Text("From \(context.attributes.originFullName)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    // Status + single countdown (tick-safe)
                    HStack(alignment: .firstTextBaseline) {
                        Text(cleanedStatus(context.state.status))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(statusColor(context.state.status))

                        Spacer()

                        if showTimerLine, let target = context.state.eta {
                            HStack(spacing: 6) {
                                Text(phaseLabel(context.attributes.phase))
                                    .font(.caption)
                                    .foregroundColor(.secondary)

                                // ✅ This is the key: interval countdown (never freezes)
                                Text(timerInterval: now...target, countsDown: true)
                                    .font(.caption.bold())
                                    .monospacedDigit()
                            }
                        }
                    }

                    LiveProgressBar(state: context.state)
                }
                .padding()
                // The background tint is a fixed near-white, so pin the content to the
                // light palette; otherwise .primary/.secondary text turns white in Dark Mode
                // and disappears.
                .environment(\.colorScheme, .light)
                .activityBackgroundTint(Color.white.opacity(0.92))
                .activitySystemActionForegroundColor(.primary)
            }

        } dynamicIsland: { context in
            DynamicIsland {

                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.flightNumber)
                            .font(.headline.bold())
                        Text("\(context.attributes.origin) → \(context.attributes.destination)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    // ✅ 1-second refresh to keep percent + any derived values in sync
                    TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                        let now = timeline.date
                        let p = timeProgress(now: now, start: context.state.startTime, end: context.state.endTime)

                        let displayProgress: Double = {
                            if isTerminalStatus(context.state.status) { return 1.0 }
                            return p ?? context.state.progress
                        }()

                        Text("\(Int(displayProgress * 100))%")
                            .font(.headline)
                            .monospacedDigit()
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    TimelineView(.periodic(from: Date(), by: 1)) { timeline in
                        let now = timeline.date

                        let showTimerLine: Bool = {
                            guard !isTerminalStatus(context.state.status) else { return false }
                            guard let eta = context.state.eta else { return false }
                            return eta > now
                        }()

                        VStack(alignment: .leading, spacing: 6) {

                            HStack(spacing: 8) {
                                if let type = context.attributes.aircraftType, !type.isEmpty {
                                    Text(type).font(.caption2.bold())
                                }
                                if let tail = context.attributes.tailNumber, !tail.isEmpty {
                                    Text(tail).font(.caption2.bold())
                                }
                                if let gate = context.attributes.gate, !gate.isEmpty {
                                    Text("Gate \(gate)").font(.caption2.bold())
                                }
                            }
                            .foregroundColor(.secondary)

                            HStack {
                                Text(cleanedStatus(context.state.status))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(statusColor(context.state.status))

                                Spacer()

                                if showTimerLine, let target = context.state.eta {
                                    // ✅ interval countdown (never freezes)
                                    Text(timerInterval: now...target, countsDown: true)
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .foregroundColor(.secondary)
                                }
                            }

                            LiveProgressBar(state: context.state)
                        }
                    }
                }

            } compactLeading: {
                Text("✈️")
            } compactTrailing: {
                // Show a live countdown when we have an ETA; a static percentage
                // never moved once the app was in the background.
                if !isTerminalStatus(context.state.status),
                   let eta = context.state.eta,
                   eta > Date() {
                    Text(timerInterval: Date()...eta, countsDown: true)
                        .font(.caption2)
                        .monospacedDigit()
                        .frame(maxWidth: 52)
                } else {
                    Text(isTerminalStatus(context.state.status) ? "Done" : "\(Int(context.state.progress * 100))%")
                        .font(.caption2)
                        .monospacedDigit()
                }
            } minimal: {
                Text("✈️")
            }
            .keylineTint(.white)
        }
    }
}
