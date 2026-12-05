//
//  RampWidget.swift
//  FlightLiveActivityExtension
//
//  "Ramp" widget for the Home Screen, Lock Screen and StandBy:
//  - While a turnaround is running: the gate, a live on-block timer against
//    the target, the departure it's working toward, and an "Off block" button
//    that ends the turn without opening the app.
//  - Otherwise: the next arrival on your shift (or at Bangor, if you haven't
//    set a shift), with a countdown and the gate.
//
//  Data comes from the app through the shared App Group (RampShared.swift and
//  NextArrivalsWidgetData.swift). Nothing here uses the network.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Timeline

struct RampEntry: TimelineEntry {
    let date: Date
    /// Running turns, oldest first.
    let turns: [TurnaroundRecord]
    /// Next arrival to show when no turn is running.
    let nextArrival: NextArrivalItem?
    /// Arrivals still to come on the shift (nil when no shift is set).
    let shiftArrivalsLeft: Int?
    let hasShift: Bool
    let hasData: Bool
}

struct RampProvider: TimelineProvider {

    func placeholder(in context: Context) -> RampEntry {
        RampSamples.running
    }

    func getSnapshot(in context: Context, completion: @escaping (RampEntry) -> Void) {
        let now = Date()
        if context.isPreview, TurnaroundShared.active().isEmpty, NextArrivalsWidgetShared.load() == nil {
            completion(RampSamples.running)
        } else {
            completion(entry(at: now))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RampEntry>) -> Void) {
        let now = Date()
        let horizon = now.addingTimeInterval(3 * 60 * 60)
        var dates: Set<Date> = [now]

        // Turn colors change at 80% and 100% of the target.
        for turn in TurnaroundShared.active() {
            let target = TimeInterval(turn.targetMinutes * 60)
            for date in [turn.onBlock.addingTimeInterval(target * 0.8), turn.targetEnd] where date > now && date < horizon {
                dates.insert(date)
            }
        }
        // Arrival stage changes (12 min out, final, touchdown, gate).
        for item in NextArrivalsWidgetShared.load()?.items ?? [] {
            for date in item.stageChangeDates where date > now && date < horizon {
                dates.insert(date)
            }
        }
        var tick = now
        while tick < horizon {
            tick = tick.addingTimeInterval(15 * 60)
            dates.insert(tick)
        }

        let entries = dates.sorted().prefix(60).map { entry(at: $0) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    private func entry(at date: Date) -> RampEntry {
        let turns = TurnaroundShared.active()
        let snapshot = NextArrivalsWidgetShared.load()
        let shift = RampShiftShared.load()

        var upcoming = (snapshot?.items ?? []).filter { item in
            guard item.isRelevant(at: date) else { return false }
            let stage = item.stage(at: date)
            return stage != .atGate && stage != .cancelled
        }
        if let shift {
            let window = shift.window(around: date)
            upcoming = upcoming.filter { item in
                guard let time = item.landingTime ?? item.gateTime else { return false }
                return window.contains(time) && shift.coversGate(item.gate)
            }
        }

        return RampEntry(
            date: date,
            turns: turns,
            nextArrival: upcoming.first,
            shiftArrivalsLeft: shift == nil ? nil : upcoming.count,
            hasShift: shift != nil,
            hasData: snapshot != nil
        )
    }
}

// MARK: - Look

private func turnColor(_ turn: TurnaroundRecord, at date: Date) -> Color {
    let elapsed = turn.elapsed(at: date)
    let target = TimeInterval(turn.targetMinutes * 60)
    if elapsed >= target { return .red }
    if elapsed >= target * 0.8 { return .orange }
    return .green
}

private func rampStageColor(_ stage: ArrivalStage) -> Color {
    switch stage {
    case .scheduled, .enroute:       return .blue
    case .approaching:               return .orange
    case .finalApproach, .cancelled: return .red
    case .landed, .taxiing, .atGate: return .green
    }
}

/// Live countdown. Under an hour "12:34", longer "1 hr, 20 min".
private struct RampWidgetCountdown: View {
    let target: Date
    let now: Date

    var body: some View {
        if target.timeIntervalSince(now) <= 60 * 60 {
            Text(timerInterval: now...max(now, target), countsDown: true)
                .monospacedDigit()
        } else {
            Text(target, style: .relative)
        }
    }
}

private struct OffBlockButton: View {
    let turn: TurnaroundRecord
    var compact = false

    var body: some View {
        Button(intent: OffBlockWidgetIntent(recordID: turn.id)) {
            Label(compact ? "Off" : "Off block", systemImage: "arrow.uturn.backward.circle.fill")
                .font(compact ? Font.caption2.bold() : Font.caption.bold())
                .lineLimit(1)
        }
        .tint(.blue)
        .accessibilityLabel("Off block at \(turn.gateLabel)")
    }
}

// MARK: Small (Home Screen and StandBy)

private struct SmallRampView: View {
    let entry: RampEntry
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    /// StandBy shows the widget big on a black screen, without its background.
    private var isStandBy: Bool { !showsBackground }

    private var headerText: String {
        guard entry.hasShift else { return "Next at BGR" }
        if let left = entry.shiftArrivalsLeft, left > 1 { return "Your shift · \(left) to go" }
        return "Next on your shift"
    }

    var body: some View {
        if let turn = entry.turns.first {
            VStack(alignment: .leading, spacing: isStandBy ? 4 : 3) {
                HStack {
                    Text(turn.gateLabel)
                        .font(isStandBy ? Font.title3.bold() : Font.headline.bold())
                    Spacer(minLength: 0)
                    if entry.turns.count > 1 {
                        Text("+\(entry.turns.count - 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                    }
                }
                Text(turn.onBlock, style: .timer)
                    .font(.system(size: isStandBy ? 44 : 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(turnColor(turn, at: entry.date))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("of \(turn.targetMinutes) min")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if let flight = turn.departureFlight, let time = turn.scheduledDeparture {
                    Text("\(flight) out \(RampFormat.time(time))")
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                OffBlockButton(turn: turn)
            }
        } else if let item = entry.nextArrival {
            let stage = item.stage(at: entry.date)
            VStack(alignment: .leading, spacing: 3) {
                Text(headerText)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Text(item.flightNumber)
                    .font(isStandBy ? Font.title2.bold() : Font.headline.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("from \(item.origin)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let target = item.countdownTarget(at: entry.date) {
                    Text(target.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    RampWidgetCountdown(target: target.date, now: entry.date)
                        .font(.system(size: isStandBy ? 40 : 24, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                HStack {
                    Text(item.stageText(at: entry.date))
                        .foregroundStyle(rampStageColor(stage))
                    Spacer(minLength: 0)
                    Text(item.gateText ?? "Gate TBD")
                }
                .font(.caption2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label("Ramp", systemImage: "timer")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(emptyText(entry))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private func emptyText(_ entry: RampEntry) -> String {
    if !entry.hasData { return "Open Airway Tracker to load arrivals" }
    if entry.hasShift { return "No more arrivals on your shift" }
    return "No turn running. Set your shift in the app to see your arrivals."
}

// MARK: Lock Screen

private struct RectangularRampView: View {
    let entry: RampEntry

    var body: some View {
        if let turn = entry.turns.first {
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: "timer")
                        Text(turn.gateLabel).bold()
                        if entry.turns.count > 1 {
                            Text("+\(entry.turns.count - 1)")
                        }
                    }
                    Text(turn.onBlock, style: .timer)
                        .font(.title3.bold())
                        .monospacedDigit()
                        .lineLimit(1)
                        .widgetAccentable()
                    Text("target \(turn.targetMinutes) min")
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                OffBlockButton(turn: turn, compact: true)
            }
            .font(.caption)
        } else if let item = entry.nextArrival {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: item.stage(at: entry.date).symbol)
                    Text(item.flightNumber).bold()
                    Spacer(minLength: 0)
                    if let gate = item.gateText { Text(gate).bold() }
                }
                Text(item.stageText(at: entry.date))
                    .lineLimit(1)
                if let target = item.countdownTarget(at: entry.date) {
                    HStack(spacing: 3) {
                        Text(target.label)
                        RampWidgetCountdown(target: target.date, now: entry.date)
                            .widgetAccentable()
                    }
                    .lineLimit(1)
                }
            }
            .font(.caption)
        } else {
            Text(emptyText(entry))
                .font(.caption)
        }
    }
}

private struct CircularRampView: View {
    let entry: RampEntry

    var body: some View {
        if let turn = entry.turns.first {
            // Ring fills as the turn uses up its target time.
            ProgressView(timerInterval: turn.onBlock...turn.targetEnd, countsDown: false) {
                Text("Gate")
            } currentValueLabel: {
                Text(TurnaroundShared.normalizedGate(turn.gate))
                    .font(.title3.bold())
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
        } else if let item = entry.nextArrival, let target = item.countdownTarget(at: entry.date) {
            // Ring empties over the last hour before touchdown (or the taxi in).
            let start = min(entry.date, target.date.addingTimeInterval(-60 * 60))
            ProgressView(timerInterval: start...target.date, countsDown: true) {
                Text(item.flightNumber)
            } currentValueLabel: {
                Text(String(item.flightNumber.filter(\.isNumber).suffix(4)))
                    .font(.caption2.bold())
                    .minimumScaleFactor(0.6)
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "airplane.arrival")
                    .font(.title3)
            }
        }
    }
}

private struct InlineRampView: View {
    let entry: RampEntry

    var body: some View {
        if let turn = entry.turns.first {
            Label {
                Text("\(turn.gateLabel) turn \(Text(turn.onBlock, style: .timer))")
            } icon: {
                Image(systemName: "timer")
            }
        } else if let item = entry.nextArrival {
            Label {
                if let landing = item.landingTime, item.stage(at: entry.date).isAirborne {
                    Text("\(item.flightNumber) lands \(RampFormat.time(landing))")
                } else {
                    Text("\(item.flightNumber) \(item.stageText(at: entry.date))")
                }
            } icon: {
                Image(systemName: "airplane.arrival")
            }
        } else {
            Text(entry.hasShift ? "No more shift arrivals" : "No BGR arrivals")
        }
    }
}

struct RampWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RampEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: RectangularRampView(entry: entry)
        case .accessoryCircular:    CircularRampView(entry: entry)
        case .accessoryInline:      InlineRampView(entry: entry)
        default:                    SmallRampView(entry: entry)
        }
    }
}

// MARK: - Widget

struct RampTurnaroundWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TurnaroundShared.widgetKind, provider: RampProvider()) { entry in
            RampWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Ramp")
        .description("Your running turnaround with an Off block button, or the next arrival on your shift.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Samples

enum RampSamples {
    static var running: RampEntry {
        let now = Date()
        let turn = TurnaroundRecord(
            gate: "3",
            arrivalFlight: "AA 5891",
            departureFlight: "AA 5120",
            scheduledDeparture: now.addingTimeInterval(22 * 60),
            onBlock: now.addingTimeInterval(-18 * 60),
            offBlock: nil,
            targetMinutes: 40
        )
        return RampEntry(
            date: now, turns: [turn], nextArrival: NextArrivalSamples.items.first,
            shiftArrivalsLeft: 4, hasShift: true, hasData: true
        )
    }

    static var waiting: RampEntry {
        RampEntry(
            date: .now, turns: [], nextArrival: NextArrivalSamples.items.first,
            shiftArrivalsLeft: 4, hasShift: true, hasData: true
        )
    }
}

#Preview(as: .systemSmall) {
    RampTurnaroundWidget()
} timeline: {
    RampSamples.running
    RampSamples.waiting
}

#Preview(as: .accessoryRectangular) {
    RampTurnaroundWidget()
} timeline: {
    RampSamples.running
    RampSamples.waiting
}
