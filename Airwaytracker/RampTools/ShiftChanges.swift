//
//  ShiftChanges.swift
//  Airwaytracker
//
//  Spots what changed for the arrivals on a shift since the last look: a new
//  gate, a cancellation, or a time that moved a lot. Kept apart from the
//  notifications so it can be tested.
//

import Foundation

enum ShiftChanges {
    /// What the person was last told (or first saw) about an arrival.
    struct Known: Codable, Equatable {
        var gate: String?
        var time: Date
        var isCancelled: Bool
    }

    struct Arrival {
        let id: String
        /// Normalized, "4"; nil when it isn't posted.
        let gate: String?
        /// Due at the gate.
        let time: Date
        let isCancelled: Bool
        /// It's in, so nothing about it is news any more.
        let isIn: Bool
    }

    enum Change: Equatable {
        case cancelled
        case gate(from: String, to: String)
        /// Minutes later than last known; negative when it's earlier.
        case time(minutes: Int)
    }

    /// Smaller moves are left to the countdowns on screen.
    static let worthTelling: TimeInterval = 20 * 60

    /// Changes by arrival id, and `known` brought up to date. An arrival seen
    /// for the first time is only remembered.
    static func update(_ known: inout [String: Known], with arrivals: [Arrival], now: Date) -> [String: [Change]] {
        var result: [String: [Change]] = [:]
        for arrival in arrivals {
            guard var last = known[arrival.id] else {
                known[arrival.id] = Known(gate: arrival.gate, time: arrival.time, isCancelled: arrival.isCancelled)
                continue
            }
            var changes: [Change] = []

            if arrival.isCancelled {
                if !last.isCancelled { changes.append(.cancelled) }
                last.isCancelled = true
            } else {
                last.isCancelled = false
                if let gate = arrival.gate {
                    // A gate going blank for a while isn't a change.
                    if let old = last.gate, old != gate, !arrival.isIn { changes.append(.gate(from: old, to: gate)) }
                    last.gate = gate
                }
                let moved = arrival.time.timeIntervalSince(last.time)
                // `last.time` stays put for small moves, so a slow creep adds up.
                if abs(moved) >= worthTelling {
                    if !arrival.isIn, arrival.time > now { changes.append(.time(minutes: Int((moved / 60).rounded()))) }
                    last.time = arrival.time
                }
            }
            known[arrival.id] = last
            if !changes.isEmpty { result[arrival.id] = changes }
        }
        known = known.filter { $0.value.time > now.addingTimeInterval(-24 * 3600) }
        return result
    }
}
