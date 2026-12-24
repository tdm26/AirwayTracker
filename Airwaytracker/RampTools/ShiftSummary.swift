//
//  ShiftSummary.swift
//  Airwaytracker
//
//  End-of-shift summary: how many arrivals came in on your shift, how many
//  turns you ran, the average turn time and how many beat the target, plus a
//  line per turn. Shown in My Shift and shared as a card image (or plain
//  text) with the crew or a lead.
//
//  Everything comes from what's already on the phone: the BGR board and the
//  turnaround timers. Nothing is uploaded.
//

import SwiftUI
import UIKit

// MARK: - Model

struct ShiftSummary {
    /// The shift being summed up, in real start/end times (no 30-minute lead-in).
    let start: Date
    let end: Date
    let hoursText: String
    let gates: [String]
    /// True while the shift is still running, so the card says "so far".
    let inProgress: Bool

    /// Arrivals that landed during the shift (at your gates, if you picked any).
    let arrivalsLanded: Int
    /// Arrivals still to come before the shift ends.
    let arrivalsToCome: Int
    let arrivalsCancelled: Int

    /// Turns that started during the shift, oldest first.
    let turns: [TurnaroundRecord]

    var finishedTurns: [TurnaroundRecord] { turns.filter { !$0.isActive } }

    var averageTurn: TimeInterval? {
        let done = finishedTurns
        guard !done.isEmpty else { return nil }
        return done.map { $0.elapsed() }.reduce(0, +) / Double(done.count)
    }

    var fastestTurn: TurnaroundRecord? {
        finishedTurns.min { $0.elapsed() < $1.elapsed() }
    }

    /// Finished turns at or under their target time.
    var turnsOnTarget: Int {
        finishedTurns.filter { ($0.minutesVersusTarget ?? 1) <= 0 }.count
    }

    /// Finished turns that pushed by their departure time, among those with one.
    var pushedOnTime: (onTime: Int, outOf: Int) {
        let withDeparture = finishedTurns.filter { $0.scheduledDeparture != nil }
        let onTime = withDeparture.filter { record in
            guard let off = record.offBlock, let due = record.scheduledDeparture else { return false }
            return off <= due.addingTimeInterval(60)
        }
        return (onTime.count, withDeparture.count)
    }

    /// Gates where you ran a turn, in number order.
    var gatesWorked: [String] {
        let unique = Set(turns.map { TurnaroundShared.normalizedGate($0.gate) })
        return unique.sorted { lhs, rhs in
            switch (Int(lhs), Int(rhs)) {
            case let (l?, r?): return l < r
            default: return lhs < rhs
            }
        }
    }

    // MARK: Building

    /// The shift you're on, or the one that just ended if you're off right now.
    @MainActor
    static func make(
        shift: RampShift,
        arrivals: [RampArrival],
        records: [TurnaroundRecord],
        now: Date = Date()
    ) -> ShiftSummary {
        let (start, end) = latestShift(shift, now: now)
        let inProgress = now < end
        let cutoff = min(now, end)

        var landed = 0, toCome = 0, cancelled = 0
        for arrival in arrivals where shift.coversGate(arrival.gate) {
            guard let time = arrival.referenceTime, time >= start, time < end else { continue }
            let stage = arrival.stage(at: now)
            if stage == .cancelled || arrival.stage == .cancelled {
                cancelled += 1
            } else if time <= cutoff || stage == .landed || stage == .taxiing || stage == .atGate {
                landed += 1
            } else {
                toCome += 1
            }
        }

        // Turns that began a little before the shift (setting up early) count too.
        let turns = records
            .filter { $0.onBlock >= start.addingTimeInterval(-30 * 60) && $0.onBlock < end }
            .sorted { $0.onBlock < $1.onBlock }

        return ShiftSummary(
            start: start,
            end: end,
            hoursText: shift.hoursText,
            gates: shift.gates,
            inProgress: inProgress,
            arrivalsLanded: landed,
            arrivalsToCome: inProgress ? toCome : 0,
            arrivalsCancelled: cancelled,
            turns: turns
        )
    }

    /// Start and end of the current shift, or of the last one if it hasn't started yet.
    static func latestShift(_ shift: RampShift, now: Date) -> (start: Date, end: Date) {
        // window() opens 30 minutes early; the summary uses the real start.
        let window = shift.window(around: now)
        let start = window.start.addingTimeInterval(30 * 60)
        if now >= start {
            return (start, window.end)
        }
        // Not on yet: sum up the previous shift.
        let calendar = RampShift.bangorCalendar
        let previousStart = calendar.date(byAdding: .day, value: -1, to: start) ?? start.addingTimeInterval(-86_400)
        let previousEnd = calendar.date(byAdding: .day, value: -1, to: window.end) ?? window.end.addingTimeInterval(-86_400)
        return (previousStart, previousEnd)
    }

    // MARK: Text

    var dateText: String {
        Self.dateFormatter.string(from: start)
    }

    /// Plain-text version for messages and the clipboard.
    var shareText: String {
        var lines: [String] = []
        lines.append("BGR ramp shift · \(dateText) · \(hoursText)\(inProgress ? " (so far)" : "")")
        var arrivalsLine = "Arrivals: \(arrivalsLanded) in"
        if arrivalsToCome > 0 { arrivalsLine += ", \(arrivalsToCome) to come" }
        if arrivalsCancelled > 0 { arrivalsLine += ", \(arrivalsCancelled) cancelled" }
        lines.append(arrivalsLine)

        let finished = finishedTurns.count
        var turnsLine = "Turns: \(finished) done"
        if turns.count > finished { turnsLine += ", \(turns.count - finished) running" }
        if let average = averageTurn { turnsLine += " · avg \(RampFormat.duration(average))" }
        lines.append(turnsLine)

        if finished > 0 {
            lines.append("On target: \(turnsOnTarget) of \(finished)")
        }
        let pushed = pushedOnTime
        if pushed.outOf > 0 {
            lines.append("Pushed on time: \(pushed.onTime) of \(pushed.outOf)")
        }
        if !gatesWorked.isEmpty {
            lines.append("Gates: \(gatesWorked.joined(separator: ", "))")
        }
        let bagsOff = turns.compactMap(\.bagsOff).reduce(0, +)
        let bagsOn = turns.compactMap(\.bagsOn).reduce(0, +)
        if bagsOff + bagsOn > 0 {
            lines.append("Bags: \(bagsOff) off, \(bagsOn) on")
        }
        for turn in turns {
            lines.append("• " + Self.turnLine(turn))
            if let note = turn.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                lines.append("   Note: \(note)")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func turnLine(_ turn: TurnaroundRecord) -> String {
        var text = "\(turn.gateLabel) \(RampFormat.time(turn.onBlock))"
        let flights = [turn.arrivalFlight, turn.departureFlight].compactMap { $0 }
        if !flights.isEmpty { text += " \(flights.joined(separator: " → "))" }
        if turn.isActive {
            text += " · running"
        } else {
            text += " · \(RampFormat.duration(turn.elapsed()))"
            if let delta = turn.minutesVersusTarget {
                text += delta <= 0 ? " (\(abs(delta)) under)" : " (+\(delta) over)"
            }
        }
        return text
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = RampShift.bangorTimeZone
        formatter.dateFormat = "EEE, MMM d"
        return formatter
    }()
}

// MARK: - Sheet

struct ShiftSummarySheet: View {
    let summary: ShiftSummary

    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var cardImage: UIImage?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ShiftSummaryCardView(summary: summary)
                        .frame(width: 340)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                        .padding(.top, 8)

                    VStack(spacing: 12) {
                        if let cardImage {
                            ShareLink(
                                item: Image(uiImage: cardImage),
                                message: Text(summary.shareText),
                                preview: SharePreview("Shift summary", image: Image(uiImage: cardImage))
                            ) {
                                Label("Share as Image", systemImage: "photo")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            ProgressView()
                        }

                        ShareLink(item: summary.shareText, subject: Text("Shift summary")) {
                            Label("Share as Text", systemImage: "text.alignleft")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            UIPasteboard.general.string = summary.shareText
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy Text",
                                  systemImage: copied ? "checkmark" : "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                    .padding(.horizontal)

                    Text("Built from the board and your turnaround timers on this phone. Nothing is uploaded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.bottom, 24)
            }
            .navigationTitle("Shift Summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: renderImage)
        }
        .presentationDetents([.large])
    }

    @MainActor
    private func renderImage() {
        let renderer = ImageRenderer(content: ShiftSummaryCardView(summary: summary).frame(width: 340))
        renderer.scale = max(displayScale, 3)
        cardImage = renderer.uiImage
    }
}

// MARK: - Card

/// The picture that gets shared. Fixed colors so it looks the same in light
/// and dark mode and in any messaging app.
struct ShiftSummaryCardView: View {
    let summary: ShiftSummary

    /// Turns listed on the card; the text version lists them all.
    private let maxTurnRows = 8

    private let accent = Color(red: 0.38, green: 0.64, blue: 1.0)
    private let positive = Color(red: 0.30, green: 0.82, blue: 0.55)
    private let warning = Color(red: 1.0, green: 0.72, blue: 0.28)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Airwaytracker · BGR Ramp", systemImage: "airplane")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(summary.dateText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(summary.inProgress ? "Shift so far" : "Shift summary")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(summary.gatesWorked.isEmpty
                     ? summary.hoursText
                     : "\(summary.hoursText) · Gates \(summary.gatesWorked.joined(separator: ", "))")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                stat("Arrivals", "\(summary.arrivalsLanded)",
                     detail: summary.arrivalsToCome > 0 ? "\(summary.arrivalsToCome) to come" : nil,
                     symbol: "airplane.arrival", color: accent)
                stat("Turns", "\(summary.finishedTurns.count)",
                     detail: summary.turns.count > summary.finishedTurns.count
                        ? "\(summary.turns.count - summary.finishedTurns.count) running" : nil,
                     symbol: "timer", color: accent)
                stat("Avg turn", summary.averageTurn.map { RampFormat.duration($0) } ?? "–",
                     detail: summary.fastestTurn.map { "Best \(RampFormat.duration($0.elapsed()))" },
                     symbol: "gauge.with.needle", color: warning)
                stat("On target", onTargetText,
                     detail: pushedDetail,
                     symbol: "checkmark.seal.fill", color: positive)
            }

            if !summary.turns.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TURNS")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.55))
                    ForEach(summary.turns.prefix(maxTurnRows)) { turn in
                        turnRow(turn)
                    }
                    if summary.turns.count > maxTurnRows {
                        Text("+ \(summary.turns.count - maxTurnRows) more")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            } else {
                Text("No turnaround timers on this shift. Start one from My Shift when an aircraft blocks in.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if summary.arrivalsCancelled > 0 {
                Text("\(summary.arrivalsCancelled) cancelled")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.42))
            }
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [Color(red: 0.02, green: 0.05, blue: 0.13), Color(red: 0.04, green: 0.17, blue: 0.36)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var onTargetText: String {
        let finished = summary.finishedTurns.count
        guard finished > 0 else { return "–" }
        return "\(summary.turnsOnTarget)/\(finished)"
    }

    private var pushedDetail: String? {
        let pushed = summary.pushedOnTime
        guard pushed.outOf > 0 else { return nil }
        return "\(pushed.onTime)/\(pushed.outOf) pushed on time"
    }

    private func stat(_ title: String, _ value: String, detail: String?, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title.uppercased(), systemImage: symbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail ?? " ")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func turnRow(_ turn: TurnaroundRecord) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(TurnaroundShared.normalizedGate(turn.gate))
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .frame(minWidth: 24)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(.white)
            Text(flightsText(turn))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(turn.isActive ? "running" : RampFormat.duration(turn.elapsed()))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
            if let delta = turn.minutesVersusTarget {
                Text(delta <= 0 ? "−\(abs(delta))" : "+\(delta)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(delta <= 0 ? positive : warning)
                    .frame(minWidth: 28, alignment: .trailing)
            }
        }
    }

    private func flightsText(_ turn: TurnaroundRecord) -> String {
        let flights = [turn.arrivalFlight, turn.departureFlight].compactMap { $0 }
        let time = RampFormat.time(turn.onBlock)
        return flights.isEmpty ? time : "\(time) · \(flights.joined(separator: " → "))"
    }
}
