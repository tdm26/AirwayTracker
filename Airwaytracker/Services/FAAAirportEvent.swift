//
//  FAAAirportEvent.swift
//  Airwaytracker
//
//  One FAA delay notice for an airport, and which flights it holds up.
//

import Foundation

struct FAAAirportEvent: Identifiable, Hashable {
    enum Kind: String {
        case groundStop = "Ground stop"
        case groundDelay = "Ground delay"
        case departureDelay = "Departure delays"
        case arrivalDelay = "Arrival delays"
        case closure = "Closure"
        case deicing = "De-icing"
        case other = "Notice"
    }

    let airport: String
    let kind: Kind
    /// "Thunderstorms, until 12:30 pm EST", "16–30 min, increasing"…
    let detail: String

    var id: String { "\(airport)-\(kind.rawValue)-\(detail)" }

    /// Ground stops and closures stop traffic; the rest slow it.
    var isSevere: Bool { kind == .groundStop || kind == .closure }

    /// The delays that hold up one flight, worst first. FAA ground stops,
    /// ground delays and arrival delays hold planes heading *to* the airport;
    /// departure delays and de-icing hold the ones leaving it.
    static func affecting(from origin: String, to destination: String, in events: [FAAAirportEvent]) -> [FAAAirportEvent] {
        events.filter { event in
            switch event.kind {
            case .groundStop, .groundDelay, .arrivalDelay:
                return event.airport == destination
            case .departureDelay, .deicing:
                return event.airport == origin
            case .closure:
                return event.airport == origin || event.airport == destination
            case .other:
                return false
            }
        }
        .sorted { $0.isSevere && !$1.isSevere }
    }
}
