//
//  NextArrivalWidget.swift
//  FlightLiveActivityExtension
//
//  Home screen / Lock Screen widget: the next arrivals at Bangor, with a
//  countdown, the stage (10 min out, final, landed, taxiing, at gate) and the gate.
//  Data comes from the app through the shared App Group (NextArrivalsWidgetData.swift).
//

import WidgetKit
import SwiftUI

// MARK: - Timeline

struct NextArrivalEntry: TimelineEntry {
    let date: Date
    /// Arrivals still worth showing at `date`, soonest first.
    let items: [NextArrivalItem]
    /// When the app last refreshed; nil if the app never ran with the widget installed.
    let updatedAt: Date?

    var isStale: Bool {
        guard let updatedAt else { return true }
        return date.timeIntervalSince(updatedAt) > 90 * 60
    }
}

struct NextArrivalProvider: TimelineProvider {

    func placeholder(in context: Context) -> NextArrivalEntry {
        NextArrivalEntry(date: .now, items: NextArrivalSamples.items, updatedAt: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (NextArrivalEntry) -> Void) {
        let now = Date()
        if context.isPreview, NextArrivalsWidgetShared.load() == nil {
            completion(NextArrivalEntry(date: now, items: NextArrivalSamples.items, updatedAt: now))
        } else {
            completion(entry(at: now, from: NextArrivalsWidgetShared.load()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextArrivalEntry>) -> Void) {
        let now = Date()
        let snapshot = NextArrivalsWidgetShared.load()

        // Redraw when a flight changes stage (12 min out, final, touchdown, gate,
        // dropping off), plus every 15 minutes so "Updated" and the order stay right.
        let horizon = now.addingTimeInterval(3 * 60 * 60)
        var dates: Set<Date> = [now]
        for item in snapshot?.items ?? [] {
            for date in item.stageChangeDates where date > now && date < horizon {
                dates.insert(date)
            }
        }
        var tick = now
        while tick < horizon {
            tick = tick.addingTimeInterval(15 * 60)
            dates.insert(tick)
        }

        let entries = dates.sorted().prefix(60).map { entry(at: $0, from: snapshot) }
        // The app pushes a reload whenever the board or a live position changes;
        // this is just a fallback so the widget never sits on old data for long.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    private func entry(at date: Date, from snapshot: NextArrivalsWidgetSnapshot?) -> NextArrivalEntry {
        NextArrivalEntry(
            date: date,
            items: (snapshot?.items ?? []).filter { $0.isRelevant(at: date) },
            updatedAt: snapshot?.updatedAt
        )
    }
}

// MARK: - Look

private func stageColor(_ stage: ArrivalStage) -> Color {
    switch stage {
    case .scheduled, .enroute:       return .blue
    case .approaching:               return .orange
    case .finalApproach:             return .red
    case .landed, .taxiing, .atGate: return .green
    case .cancelled:                 return .red
    }
}

private let bangorClock: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York") ?? .current
    formatter.dateFormat = "h:mm a"
    return formatter
}()

private func bangorTime(_ date: Date) -> String {
    bangorClock.string(from: date)
}

/// Countdown that ticks on its own. Under an hour: "12:34". Longer: "1 hr, 20 min".
private struct CountdownText: View {
    let target: Date
    let now: Date

    var body: some View {
        if target.timeIntervalSince(now) <= 60 * 60 {
            Text(timerInterval: now...target, countsDown: true)
                .monospacedDigit()
        } else {
            Text(target, style: .relative)
        }
    }
}

/// The 5 steps a ramp agent cares about: 10 min out, final, landed, taxi, gate.
private struct StageSteps: View {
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
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(index <= current ? stageColor(stage) : Color.secondary.opacity(0.25))
                    .frame(height: 4)
            }
        }
    }
}

private struct EmptyArrivalsView: View {
    let entry: NextArrivalEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("BGR arrivals", systemImage: "airplane.arrival")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(entry.updatedAt == nil ? "Open Airway Tracker to load arrivals" : "No more arrivals right now")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct UpdatedLine: View {
    let entry: NextArrivalEntry

    var body: some View {
        if entry.isStale {
            Text("Open the app to refresh")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .lineLimit(1)
        } else if let updatedAt = entry.updatedAt {
            Text("Updated \(bangorTime(updatedAt))")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: Small: the very next arrival

private struct SmallArrivalView: View {
    let entry: NextArrivalEntry
    /// False in StandBy (phone on its side, charging): the widget is shown big on black.
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        if let item = entry.items.first {
            let stage = item.stage(at: entry.date)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(item.flightNumber)
                        .font(.headline.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if item.isLive {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
                }
                Text("from \(item.origin)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if let target = item.countdownTarget(at: entry.date) {
                    Text(target.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    CountdownText(target: target.date, now: entry.date)
                        .font(showsBackground ? Font.title2.bold() : Font.system(size: 40, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    Image(systemName: stage.symbol)
                        .font(.title2)
                        .foregroundStyle(stageColor(stage))
                }

                Text(item.stageText(at: entry.date))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(stageColor(stage))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                HStack {
                    Text(item.gateText ?? "Gate TBD")
                        .font(.caption2.bold())
                    Spacer(minLength: 0)
                    if entry.items.count > 1 {
                        Text("+\(entry.items.count - 1) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                StageSteps(stage: stage)
            }
        } else {
            EmptyArrivalsView(entry: entry)
        }
    }
}

// MARK: Medium: the next 3 arrivals

private struct ArrivalRow: View {
    let item: NextArrivalItem
    let now: Date

    var body: some View {
        let stage = item.stage(at: now)
        HStack(spacing: 8) {
            Image(systemName: stage.symbol)
                .font(.body)
                .foregroundStyle(stageColor(stage))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(item.flightNumber)
                        .font(.subheadline.bold())
                    Text("from \(item.origin)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Text(item.stageText(at: now))
                    .font(.caption)
                    .foregroundStyle(stageColor(stage))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                if let target = item.countdownTarget(at: now) {
                    CountdownText(target: target.date, now: now)
                        .font(.subheadline.bold())
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .frame(maxWidth: 110, alignment: .trailing)
                } else if let time = item.gateTime ?? item.landingTime {
                    Text(bangorTime(time))
                        .font(.subheadline.bold())
                        .monospacedDigit()
                }
                Text(item.gateText ?? "Gate TBD")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct MediumArrivalsView: View {
    let entry: NextArrivalEntry

    var body: some View {
        if entry.items.isEmpty {
            EmptyArrivalsView(entry: entry)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Next arrivals · BGR", systemImage: "airplane.arrival")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    UpdatedLine(entry: entry)
                }
                ForEach(entry.items.prefix(3)) { item in
                    ArrivalRow(item: item, now: entry.date)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: Lock Screen

private struct RectangularArrivalView: View {
    let entry: NextArrivalEntry

    var body: some View {
        if let item = entry.items.first {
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
                        CountdownText(target: target.date, now: entry.date)
                    }
                    .lineLimit(1)
                }
            }
            .font(.caption)
        } else {
            Text(entry.updatedAt == nil ? "Open Airway Tracker" : "No BGR arrivals right now")
                .font(.caption)
        }
    }
}

/// Lock Screen ring: empties over the last hour before touchdown (then the taxi in).
private struct CircularArrivalView: View {
    let entry: NextArrivalEntry

    var body: some View {
        if let item = entry.items.first, let target = item.countdownTarget(at: entry.date) {
            let start = min(entry.date, target.date.addingTimeInterval(-60 * 60))
            ProgressView(timerInterval: start...target.date, countsDown: true) {
                Text(item.flightNumber)
            } currentValueLabel: {
                VStack(spacing: 0) {
                    Image(systemName: item.stage(at: entry.date).symbol)
                        .font(.system(size: 10))
                    Text(String(item.flightNumber.filter(\.isNumber).suffix(4)))
                        .font(.system(size: 11, weight: .bold))
                        .minimumScaleFactor(0.6)
                }
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
        } else if let item = entry.items.first {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: item.stage(at: entry.date).symbol)
                    Text(item.gateText.map { String($0.filter(\.isNumber)) } ?? "–")
                        .font(.caption.bold())
                }
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "airplane.arrival")
                    .font(.title3)
            }
        }
    }
}

/// One line above the Lock Screen clock.
private struct InlineArrivalView: View {
    let entry: NextArrivalEntry

    var body: some View {
        if let item = entry.items.first {
            Label {
                if let landing = item.landingTime, item.stage(at: entry.date).isAirborne {
                    Text("\(item.flightNumber) lands \(bangorTime(landing))")
                } else {
                    Text("\(item.flightNumber) \(item.stageText(at: entry.date))")
                }
            } icon: {
                Image(systemName: "airplane.arrival")
            }
        } else {
            Text("No BGR arrivals")
        }
    }
}

struct NextArrivalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextArrivalEntry

    var body: some View {
        switch family {
        case .systemMedium:
            MediumArrivalsView(entry: entry)
        case .accessoryRectangular:
            RectangularArrivalView(entry: entry)
        case .accessoryCircular:
            CircularArrivalView(entry: entry)
        case .accessoryInline:
            InlineArrivalView(entry: entry)
        default:
            SmallArrivalView(entry: entry)
        }
    }
}

// MARK: - Widget

struct NextArrivalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextArrivalsWidgetShared.widgetKind, provider: NextArrivalProvider()) { entry in
            NextArrivalWidgetView(entry: entry)
                .nextArrivalBackground()
        }
        .configurationDisplayName("Next arrival")
        .description("The next flights landing at Bangor: countdown, where they are, and the gate.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private extension View {
    /// iOS 17 needs a container background (and adds the margins itself);
    /// iOS 16 needs the padding added by hand.
    @ViewBuilder
    func nextArrivalBackground() -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            containerBackground(.fill.tertiary, for: .widget)
        } else {
            padding()
        }
    }
}

// MARK: - Samples (widget gallery and previews)

enum NextArrivalSamples {
    static var items: [NextArrivalItem] {
        let now = Date()
        return [
            NextArrivalItem(
                id: "sample1", flightNumber: "AA 5891", origin: "PHL",
                stage: .approaching,
                landingTime: now.addingTimeInterval(9 * 60),
                gateTime: now.addingTimeInterval(14 * 60),
                gate: "3", source: "Live radar", isLive: true
            ),
            NextArrivalItem(
                id: "sample2", flightNumber: "AA 4410", origin: "DCA",
                stage: .enroute,
                landingTime: now.addingTimeInterval(48 * 60),
                gateTime: now.addingTimeInterval(53 * 60),
                gate: "5", source: "FlightStats", isLive: false
            ),
            NextArrivalItem(
                id: "sample3", flightNumber: "AA 5120", origin: "CLT",
                stage: .scheduled,
                landingTime: now.addingTimeInterval(2 * 60 * 60),
                gateTime: now.addingTimeInterval(2 * 60 * 60 + 5 * 60),
                gate: nil, source: "Schedule", isLive: false
            )
        ]
    }
}

@available(iOS 17.0, *)
#Preview(as: .systemSmall) {
    NextArrivalWidget()
} timeline: {
    NextArrivalEntry(date: .now, items: NextArrivalSamples.items, updatedAt: .now)
}

@available(iOS 17.0, *)
#Preview(as: .systemMedium) {
    NextArrivalWidget()
} timeline: {
    NextArrivalEntry(date: .now, items: NextArrivalSamples.items, updatedAt: .now)
}
