//
//  FlightAttributes.swift
//  Airwaytracker
//
//  Created by CodeU on 1/22/26.
//

import Foundation
import ActivityKit

///  Explicitly tells the widget if it’s tracking an ARRIVAL or a DEPARTURE
enum FlightPhase: String, Codable, Hashable {
    case arrival
    case departure
}

/// Arrival steps a ramp agent cares about, in order.
enum ArrivalStage: String, Codable, Hashable {
    case scheduled
    case enroute
    case approaching      // roughly 10 minutes out
    case finalApproach    // lined up for the runway
    case landed           // on the runway / rolling out
    case taxiing          // taxiing to the gate
    case atGate
    case cancelled

    var title: String {
        switch self {
        case .scheduled:     return "Scheduled"
        case .enroute:       return "En route"
        case .approaching:   return "Approaching"
        case .finalApproach: return "Final approach"
        case .landed:        return "Landed"
        case .taxiing:       return "Taxiing to gate"
        case .atGate:        return "At gate"
        case .cancelled:     return "Cancelled"
        }
    }

    var symbol: String {
        switch self {
        case .scheduled:     return "clock"
        case .enroute:       return "airplane"
        case .approaching:   return "airplane.arrival"
        case .finalApproach: return "airplane.arrival"
        case .landed:        return "airplane.circle.fill"
        case .taxiing:       return "arrow.triangle.turn.up.right.circle.fill"
        case .atGate:        return "checkmark.circle.fill"
        case .cancelled:     return "xmark.octagon.fill"
        }
    }

    /// Still in the air: count down to touchdown. On the ground: count down to the gate.
    var isAirborne: Bool {
        switch self {
        case .scheduled, .enroute, .approaching, .finalApproach: return true
        default: return false
        }
    }
}

struct FlightAttributes: ActivityAttributes {

    public struct ContentState: Codable, Hashable {
        var status: String
        var progress: Double

        /// We reuse `eta` as the “target time”:
        /// - Arrival: ETA
        /// - Departure: ETD
        var eta: Date?

        /// Window for time-based progress (optional)
        var startTime: Date?
        var endTime: Date?

        // ── Ramp arrival details (arrivals only; all optional so older
        //    activities still decode) ──

        /// Where the arriving aircraft is: ~10 min out, final, landed, taxiing…
        var stage: ArrivalStage? = nil
        /// Touchdown time: estimated while airborne, actual once landed.
        var landingTime: Date? = nil
        /// Estimated (or actual) time the aircraft blocks in at the gate.
        var gateTime: Date? = nil
        /// Compass side the aircraft is approaching from, e.g. "NW".
        var approachFrom: String? = nil
        /// Runway it's landing on, e.g. "15" or "33".
        var runway: String? = nil
        /// True when the runway comes from the aircraft lined up on final,
        /// false when it's a guess from the wind.
        var runwayConfirmed: Bool? = nil
        /// Gate as known now (gates get assigned or changed after tracking starts).
        var liveGate: String? = nil
        /// Where the times come from: "Live radar", "FlightStats", "Arrivals board", "Schedule".
        var timeSource: String? = nil
    }

    // internal unique identifier
    var id: String

    // user-facing
    var flightNumber: String      // "AA 5835"

    // short airport codes for compact UI
    var origin: String            // "PHL"
    var destination: String       // "BGR"

    // full place name (what you asked for)
    var originFullName: String    // "Philadelphia, PA"

 
    var phase: FlightPhase        // arrival / departure

    // optional extras
    var gate: String?
    var aircraftType: String?
    var tailNumber: String?
}

