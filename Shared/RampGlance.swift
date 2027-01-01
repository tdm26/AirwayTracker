//
//  RampGlance.swift
//  Airwaytracker (iPhone) + AirwaytrackerWatch
//
//  What a ramp agent needs on the wrist: running turns, with the timer and
//  gate, and the next aircraft on the shift. The iPhone builds it and sends it
//  with the flight list. Compiled into both apps, so keep it Foundation only.
//

import Foundation

struct RampGlance: Codable, Equatable {
    struct Turn: Codable, Hashable, Identifiable {
        let id: UUID
        var gateLabel: String        // "Gate 3"
        var onBlock: Date
        var targetMinutes: Int

        var targetEnd: Date { onBlock.addingTimeInterval(TimeInterval(targetMinutes * 60)) }
    }

    struct Arrival: Codable, Hashable, Identifiable {
        let id: String
        var label: String            // "AA 5891"
        var origin: String           // "PHL"
        var gateLabel: String?
        /// Touchdown, or the gate time when that's all there is.
        var time: Date
        /// When the plane goes back out, if the board says.
        var departs: Date?
        /// Too little time to turn it. Optional so older saved copies still load.
        var isTight: Bool?
    }

    var turns: [Turn]
    var arrivals: [Arrival]
    var generatedAt: Date

    static let empty = RampGlance(turns: [], arrivals: [], generatedAt: .distantPast)

    /// Key in WatchConnectivity messages and in the Watch's saved copy.
    static let storageKey = "rampGlance.v1"
    /// Message that ends a turn: the value is the turn's id.
    static let offBlockKey = "offBlock"

    /// The Watch may show a copy that is a while old, so drop what has landed.
    func upcoming(at date: Date) -> [Arrival] {
        arrivals.filter { $0.time > date }
    }

    /// Same content, whenever it was made.
    func hasSameContent(as other: RampGlance) -> Bool {
        turns == other.turns && arrivals == other.arrivals
    }

    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    static func decode(_ data: Data?) -> RampGlance? {
        data.flatMap { try? JSONDecoder().decode(RampGlance.self, from: $0) }
    }
}
