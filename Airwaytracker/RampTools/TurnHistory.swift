//
//  TurnHistory.swift
//  Airwaytracker
//
//  What the last 30 days of turns add up to: the typical turn, how often
//  flights pushed on time, and what held them up.
//
//  Foundation only, so LogicTests can run it.
//

import Foundation

struct TurnHistory: Equatable {
    struct GateLine: Equatable, Identifiable {
        let gate: String
        let turns: Int
        let typical: TimeInterval
        var id: String { gate }
    }

    struct ReasonLine: Equatable, Identifiable {
        let reason: DelayReason
        let count: Int
        var id: String { reason.rawValue }
    }

    /// Longer than this is an overnight aircraft or a forgotten "Off block",
    /// and would say nothing about how fast turns go.
    static let longestTurn: TimeInterval = 4 * 60 * 60

    let turns: Int
    /// The middle turn, which one bad day can't drag up like an average.
    let typical: TimeInterval?
    let onTarget: Int
    let pushedOnTime: Int
    /// Turns with a known departure time.
    let withDeparture: Int
    let gates: [GateLine]
    let reasons: [ReasonLine]
    /// Late departures nobody picked a reason for.
    let lateWithoutReason: Int

    init(records: [TurnaroundRecord], days: Int = 30, now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-TimeInterval(days) * 24 * 60 * 60)
        let finished = records.filter { !$0.isActive && $0.onBlock >= cutoff && $0.onBlock <= now }
        let normal = finished.filter { $0.elapsed() <= Self.longestTurn }

        turns = finished.count
        typical = Self.median(normal.map { $0.elapsed() })
        onTarget = finished.filter { ($0.minutesVersusTarget ?? 1) <= 0 }.count

        let departures = finished.filter { $0.scheduledDeparture != nil }
        let late = departures.filter { $0.minutesLate() != nil }
        withDeparture = departures.count
        pushedOnTime = departures.count - late.count

        gates = Dictionary(grouping: normal) { RampShift.normalizedGate($0.gate) }
            .compactMap { gate, records in
                Self.median(records.map { $0.elapsed() }).map {
                    GateLine(gate: gate, turns: records.count, typical: $0)
                }
            }
            .sorted { $0.gate.localizedStandardCompare($1.gate) == .orderedAscending }

        reasons = Dictionary(grouping: late.compactMap(\.delayReason)) { $0 }
            .map { ReasonLine(reason: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.reason.title) < ($0.count, $1.reason.title) }
        lateWithoutReason = late.filter { $0.delayReason == nil }.count
    }

    static func median(_ values: [TimeInterval]) -> TimeInterval? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
