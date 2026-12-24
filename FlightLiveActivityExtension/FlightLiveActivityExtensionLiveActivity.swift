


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

/// The flight's plane from the side, in its airline's colors. Shows nothing
/// when the type isn't known. Made by tools/aircraft_sprites/pack_sprites.py.
struct FlightPlanePicture: View {
    let attributes: FlightAttributes

    var body: some View {
        if let type = attributes.aircraftType,
           let shape = AircraftShape.known(typeCode: type, typeDescription: type) {
            let livery = AircraftLivery.resolve(flightNumber: attributes.flightNumber)
            let name = "Planes/\(shape.rawValue)"
            ZStack {
                Image(name).resizable()
                Image(name + "_tail").resizable().renderingMode(.template)
                    .foregroundStyle(Color(uiColor: livery.tail.uiColor))
                Image(name + "_accent").resizable().renderingMode(.template)
                    .foregroundStyle(Color(uiColor: livery.accent.uiColor))
            }
            .aspectRatio(3, contentMode: .fit)
            .accessibilityHidden(true)
        }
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


// MARK: - Ramp arrival views (stage, countdown, direction, gate)

private let bangorTimeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York") ?? .current
    formatter.dateFormat = "h:mma"
    return formatter
}()

private func bangorTime(_ date: Date) -> String {
    bangorTimeFormatter.string(from: date)
        .replacingOccurrences(of: "AM", with: "A")
        .replacingOccurrences(of: "PM", with: "P")
}

private func rampColor(_ stage: ArrivalStage) -> Color {
    switch stage {
    case .scheduled, .enroute: return .blue
    case .approaching:         return .orange
    case .finalApproach:       return .red
    case .landed, .taxiing, .atGate: return .green
    case .cancelled:           return .red
    }
}

private func gateText(_ state: FlightAttributes.ContentState, _ attributes: FlightAttributes) -> String? {
    guard let raw = (state.liveGate ?? attributes.gate)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !raw.isEmpty, raw != "-" else { return nil }
    return raw.uppercased().hasPrefix("GATE") ? raw : "Gate \(raw)"
}

/// Stage name for the widget. The app's status text has minutes baked in
/// ("Lands in 9m"), which would freeze on the Lock Screen, so we show the stage
/// here and let the ticking timer carry the minutes.
private func stageLine(_ state: FlightAttributes.ContentState, _ attributes: FlightAttributes) -> String {
    guard let stage = state.stage else { return state.status }
    switch stage {
    case .taxiing:
        return "Taxiing to \(gateText(state, attributes) ?? "gate")"
    case .approaching:
        return "Approaching BGR"
    default:
        return stage.title
    }
}

/// What the big countdown counts to right now: touchdown while airborne, the gate after.
private func countdownTarget(_ state: FlightAttributes.ContentState) -> (label: String, date: Date)? {
    guard let stage = state.stage else { return nil }
    let now = Date()
    if stage.isAirborne, let landing = state.landingTime, landing > now {
        return ("Lands in", landing)
    }
    if (stage == .landed || stage == .taxiing), let gate = state.gateTime, gate > now {
        return ("At gate in", gate)
    }
    return nil
}

private struct RampStepBar: View {
    let stage: ArrivalStage

    private var current: Int {
        switch stage {
        case .approaching:   return 0
        case .finalApproach: return 1
        case .landed:        return 2
        case .taxiing:       return 3
        case .atGate:        return 4
        default:             return -1
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(index <= current ? rampColor(stage) : Color.secondary.opacity(0.25))
                    .frame(height: 5)
            }
        }
    }
}

private struct RampCountdown: View {
    let state: FlightAttributes.ContentState
    let attributes: FlightAttributes
    var font: Font = .title3.bold()

    var body: some View {
        if let target = countdownTarget(state) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(target.label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(timerInterval: Date()...target.date, countsDown: true)
                    .font(font)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        } else if state.stage == .atGate {
            Text(gateText(state, attributes).map { "At \($0)" } ?? "At gate")
                .font(font)
                .foregroundColor(.green)
        } else if state.stage == .finalApproach {
            Text("Landing")
                .font(font)
                .foregroundColor(.red)
        }
    }
}

private struct RampDetailsLine: View {
    let state: FlightAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            if let from = state.approachFrom {
                InfoChip(text: "From \(from)")
            }
            if let runway = state.runway {
                InfoChip(text: state.runwayConfirmed == true ? "RWY \(runway)" : "RWY \(runway)?")
            }
            Spacer(minLength: 0)
            if let landing = state.landingTime {
                Text("\(state.stage?.isAirborne == true ? "Lands" : "Landed") \(bangorTime(landing))")
                    .font(.caption2.bold())
                    .monospacedDigit()
            }
            if let gate = state.gateTime, state.stage != .atGate {
                Text("Gate ~\(bangorTime(gate))")
                    .font(.caption2.bold())
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
    }
}

struct RampLockScreenView: View {
    let state: FlightAttributes.ContentState
    let attributes: FlightAttributes

    var body: some View {
        let stage = state.stage ?? .scheduled

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(attributes.flightNumber)
                    .font(.headline.bold())
                if let type = attributes.aircraftType, !type.isEmpty {
                    InfoChip(text: type)
                }
                if let gate = gateText(state, attributes) {
                    InfoChip(text: gate)
                }
                Spacer()
                Text("\(attributes.origin) → \(attributes.destination)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            HStack(alignment: .center) {
                Label(stageLine(state, attributes), systemImage: stage.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rampColor(stage))
                    .lineLimit(1)
                Spacer()
                FlightPlanePicture(attributes: attributes)
                    .frame(height: 30)
                RampCountdown(state: state, attributes: attributes)
            }

            RampDetailsLine(state: state)

            RampStepBar(stage: stage)

            if let source = state.timeSource {
                Text("Times from \(source)")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding()
    }
}

struct FlightLiveActivityExtensionLiveActivity: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightAttributes.self) { context in
          if context.attributes.phase == .arrival, context.state.stage != nil {
            RampLockScreenView(state: context.state, attributes: context.attributes)
                .environment(\.colorScheme, .light)
                .activityBackgroundTint(Color.white.opacity(0.92))
                .activitySystemActionForegroundColor(.primary)
          } else {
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

                    HStack {
                        Text("From \(context.attributes.originFullName)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        FlightPlanePicture(attributes: context.attributes)
                            .frame(height: 30)
                    }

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
          }

        } dynamicIsland: { context in
          if context.attributes.phase == .arrival, let stage = context.state.stage {
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.flightNumber)
                            .font(.headline.bold())
                        if let from = context.state.approachFrom {
                            Text("From \(from)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else if let gate = gateText(context.state, context.attributes) {
                            Text(gate)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RampCountdown(state: context.state, attributes: context.attributes, font: .headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(stageLine(context.state, context.attributes), systemImage: stage.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(rampColor(stage))
                            .lineLimit(1)
                        RampDetailsLine(state: context.state)
                        RampStepBar(stage: stage)
                    }
                }
            } compactLeading: {
                Image(systemName: stage.symbol)
                    .foregroundColor(rampColor(stage))
            } compactTrailing: {
                if let target = countdownTarget(context.state) {
                    Text(timerInterval: Date()...target.date, countsDown: true)
                        .font(.caption2)
                        .monospacedDigit()
                        .frame(maxWidth: 52)
                } else if let gate = context.state.liveGate ?? context.attributes.gate, !gate.isEmpty {
                    Text(gate)
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .frame(maxWidth: 52)
                } else {
                    Text(stage == .atGate ? "In" : "—")
                        .font(.caption2)
                }
            } minimal: {
                Image(systemName: stage.symbol)
                    .foregroundColor(rampColor(stage))
            }
            .keylineTint(rampColor(stage))
          } else {
            return DynamicIsland {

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
}
