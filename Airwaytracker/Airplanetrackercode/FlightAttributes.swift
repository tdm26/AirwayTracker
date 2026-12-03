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

