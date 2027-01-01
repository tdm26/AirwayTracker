//
//  PlannedTurn.swift
//  Airwaytracker
//
//  Which departure each arriving plane goes out as, how long it has on the
//  ground, and whether a late arrival leaves too little time to turn it.
//

import Foundation

struct PlannedTurn: Equatable {
    let departureID: String
    /// "AA 4351"
    let label: String
    let destination: String
    let departs: Date
    /// Time at the gate before departure; negative when it lands too late.
    let ground: TimeInterval
    /// When the plane could be ready, if that's later than its departure time.
    let readyLate: Date?

    struct Arrival {
        let id: String
        let label: String
        /// Normalized, "4".
        let gate: String?
        let scheduled: Date?
        let atGate: Date
    }

    struct Departure {
        let id: String
        let label: String
        let destination: String
        let gate: String?
        let scheduled: Date?
        let departs: Date
    }

    /// Longer than this and it isn't a turn: the plane stays, or it's another plane.
    static let longestTurn: TimeInterval = 5 * 3600
    /// A late plane can still be meant for a departure this long before it arrives.
    static let latestArrival: TimeInterval = 3 * 3600
    /// A few minutes short isn't worth a warning.
    static let slack: TimeInterval = 5 * 60

    /// Pairs by flight number first (most Bangor flights go back out under the
    /// same one), then by gate in time order. Each departure is used once.
    /// Leave out departures that are cancelled or already gone.
    static func pair(arrivals: [Arrival], departures: [Departure], target: TimeInterval) -> [String: PlannedTurn] {
        var left = departures.sorted { ($0.scheduled ?? $0.departs) < ($1.scheduled ?? $1.departs) }
        var result: [String: PlannedTurn] = [:]
        let inOrder = arrivals.sorted { ($0.scheduled ?? $0.atGate) < ($1.scheduled ?? $1.atGate) }

        func take(for arrival: Arrival, where matches: (Departure) -> Bool) {
            guard result[arrival.id] == nil, let index = left.firstIndex(where: { departure in
                let ground = departure.departs.timeIntervalSince(arrival.atGate)
                guard ground > -latestArrival, ground < longestTurn else { return false }
                // A plane can't be booked to leave before it was booked to arrive.
                if let out = departure.scheduled, let arrives = arrival.scheduled, out <= arrives { return false }
                return matches(departure)
            }) else { return }
            result[arrival.id] = turn(arrival, left.remove(at: index), target: target)
        }

        for arrival in inOrder { take(for: arrival) { $0.label == arrival.label } }
        for arrival in inOrder {
            guard let gate = arrival.gate else { continue }
            take(for: arrival) { $0.gate == gate }
        }
        return result
    }

    private static func turn(_ arrival: Arrival, _ departure: Departure, target: TimeInterval) -> PlannedTurn {
        // A turn the airline booked shorter than your target isn't tight by itself.
        var needed = target
        if let out = departure.scheduled, let arrives = arrival.scheduled {
            needed = min(target, out.timeIntervalSince(arrives))
        }
        let ready = arrival.atGate.addingTimeInterval(needed)
        return PlannedTurn(
            departureID: departure.id,
            label: departure.label,
            destination: departure.destination,
            departs: departure.departs,
            ground: departure.departs.timeIntervalSince(arrival.atGate),
            readyLate: ready.timeIntervalSince(departure.departs) > slack ? ready : nil
        )
    }
}
