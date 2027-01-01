//
//  ShiftNowCard.swift
//  Airwaytracker
//
//  The one thing to know when you open the app at work: the turn you're
//  running, or the next aircraft coming to your gates. Between shifts it shows
//  when the next one starts. Sits near the top of Home once a shift is set.
//

import SwiftUI

struct ShiftNowCard: View {
    let shift: RampShift

    @ObservedObject private var fetcher = FlightFetcher.shared
    @ObservedObject private var store = TurnaroundStore.shared
    @ObservedObject private var trackedStore = TrackedFlightsStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 12) {
                Image(systemName: "person.badge.clock.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.onAccent)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.accent.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    content(now: context.date)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.tertiaryText)
                    .accessibilityHidden(true)
            }
        }
        .glassCard(padding: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if let turn = store.active.first {
            headline(Text("Turn running at \(turn.gateLabel)"))
            let left = turn.deadline.timeIntervalSince(now)
            if left >= 0 {
                detail(Text("\(RampFormat.duration(turn.elapsed(at: now))) so far, \(RampFormat.duration(left)) left"))
            } else {
                detail(Text("\(RampFormat.duration(turn.elapsed(at: now))) so far, \(RampFormat.duration(-left)) over"), color: AppTheme.danger)
            }
        } else if shift.isOnShift(at: now) {
            if let next = nextArrival(now: now), let time = next.landingTime ?? next.gateTime {
                headline(Text("Next: \(next.label) from \(next.origin)"))
                let gate = next.gateLabel ?? "Gate TBD"
                detail(next.landingTime == nil
                       ? Text("At gate \(RampFormat.time(time)) · \(gate)")
                       : Text("Lands \(RampFormat.time(time)) · \(gate)"))
                if let ready = plannedTurn(for: next, now: now)?.readyLate {
                    detail(Text("Tight turn: ready about \(RampFormat.time(ready))"), color: AppTheme.warning)
                }
            } else {
                headline(Text("No more arrivals this shift"))
                detail(Text("On shift until \(RampFormat.time(shift.window(around: now).end))"))
            }
        } else {
            let window = shift.window(around: now)
            // The window opens 30 minutes before the shift does.
            let start = window.start.addingTimeInterval(30 * 60)
            headline(Text("My Shift"))
            detail(Text("Next shift \(MyShiftView.dayPrefix(window.start, now: now))\(RampFormat.time(start)) – \(RampFormat.time(window.end))"))
        }
    }

    private func headline(_ text: Text) -> some View {
        text
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private func detail(_ text: Text, color: Color = AppTheme.secondaryText) -> some View {
        text
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(2)
    }

    private func plannedTurn(for arrival: RampArrival, now: Date) -> PlannedTurn? {
        RampBoard.plannedTurns(
            arrivals: RampBoard.arrivals(from: fetcher, now: now),
            departures: RampBoard.departures(from: fetcher),
            targetMinutes: store.targetMinutes
        )[arrival.id]
    }

    /// The next aircraft still in the air for this shift.
    private func nextArrival(now: Date) -> RampArrival? {
        RampBoard.shiftArrivals(
            RampBoard.arrivals(from: fetcher, now: now),
            shift: shift,
            trackedIDs: Set(trackedStore.myFlights.map(\.id)),
            now: now
        )
        .first { arrival in
            arrival.stage(at: now) != .cancelled
                && (arrival.landingTime ?? arrival.gateTime ?? .distantPast) > now
        }
    }
}
