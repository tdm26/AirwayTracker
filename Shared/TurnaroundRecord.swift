//
//  TurnaroundRecord.swift
//  Airwaytracker (iPhone app) + FlightLiveActivityExtension (widgets)
//
//  One aircraft's time at a gate: on-block, off-block, the checklist, bags and
//  why it left late. Saving and loading is in RampShared.swift.
//
//  Foundation only, so LogicTests can run it.
//

import Foundation

// MARK: - Turnaround

struct TurnaroundRecord: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    /// Gate number as the board shows it, e.g. "3".
    var gate: String
    /// "AA 5891" - the flight that came in. Optional: the timer works without it.
    var arrivalFlight: String?
    /// "AA 5120" - the flight going out of the same gate, when known.
    var departureFlight: String?
    /// Scheduled (or delayed) departure time of `departureFlight`.
    var scheduledDeparture: Date?
    /// Aircraft at the gate.
    var onBlock: Date
    /// Pushback. Nil while the turn is still going.
    var offBlock: Date?
    /// How long this turn should take, in minutes.
    var targetMinutes: Int
    /// Checklist steps ticked off (TurnStep raw value) and when. Optional so
    /// turns saved before the checklist existed still load.
    var steps: [String: Date]?
    /// Bags counted off the inbound flight and onto the outbound one.
    var bagsOff: Int?
    var bagsOn: Int?
    /// "Late fuel truck", "gate-checked stroller at door"...
    var note: String?
    /// Why it left late (DelayReason raw value). Kept as text so a reason
    /// added in a newer version can't make an older one drop the whole list.
    var delay: String?

    var isActive: Bool { offBlock == nil }

    var targetEnd: Date { onBlock.addingTimeInterval(TimeInterval(targetMinutes * 60)) }

    /// When the aircraft should be off the gate: the departure time if we know it,
    /// otherwise on-block plus the target.
    var deadline: Date { scheduledDeparture ?? targetEnd }

    func elapsed(at date: Date = Date()) -> TimeInterval {
        max(0, (offBlock ?? date).timeIntervalSince(onBlock))
    }

    /// Minutes over the target (positive) or under it (negative), once finished.
    var minutesVersusTarget: Int? {
        guard let offBlock else { return nil }
        return Int((offBlock.timeIntervalSince(onBlock) / 60).rounded()) - targetMinutes
    }

    /// Minutes past the departure time at pushback (or now, while the turn is
    /// running). Nil when it isn't late or there's no departure time. Under a
    /// minute counts as on time.
    func minutesLate(at date: Date = Date()) -> Int? {
        guard let scheduledDeparture else { return nil }
        let minutes = Int(((offBlock ?? date).timeIntervalSince(scheduledDeparture) / 60).rounded(.down))
        return minutes >= 1 ? minutes : nil
    }

    var delayReason: DelayReason? {
        get { delay.flatMap(DelayReason.init(rawValue:)) }
        set { delay = newValue?.rawValue }
    }

    var gateLabel: String {
        let raw = gate.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.uppercased().hasPrefix("GATE") ? raw : "Gate \(raw)"
    }
}

// MARK: - Turn checklist

/// The ground work of a regional jet turn, in the usual order. A memory aid
/// only: the airline's own procedures decide what has to be done.
enum TurnStep: String, CaseIterable, Identifiable {
    case chocks, cones, groundPower, bagsOff, lavatory, water, fuel, bagsOn, walkaround, doorsClosed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chocks: return "Chocks in"
        case .cones: return "Cones out"
        case .groundPower: return "Ground power on"
        case .bagsOff: return "Bags off"
        case .lavatory: return "Lavatory serviced"
        case .water: return "Water filled"
        case .fuel: return "Fueled"
        case .bagsOn: return "Bags loaded"
        case .walkaround: return "Walkaround and FOD check"
        case .doorsClosed: return "Cargo doors closed"
        }
    }

    var symbol: String {
        switch self {
        case .chocks: return "square.split.bottomrightquarter.fill"
        case .cones: return "cone.fill"
        case .groundPower: return "bolt.fill"
        case .bagsOff: return "suitcase.fill"
        case .lavatory: return "toilet.fill"
        case .water: return "drop.fill"
        case .fuel: return "fuelpump.fill"
        case .bagsOn: return "suitcase.rolling.fill"
        case .walkaround: return "figure.walk"
        case .doorsClosed: return "door.left.hand.closed"
        }
    }
}

extension TurnaroundRecord {
    func isDone(_ step: TurnStep) -> Bool { steps?[step.rawValue] != nil }

    var stepsDone: Int { TurnStep.allCases.filter(isDone).count }

    /// The first step not ticked yet.
    var nextStep: TurnStep? { TurnStep.allCases.first { !isDone($0) } }

    mutating func toggle(_ step: TurnStep, at date: Date = Date()) {
        var all = steps ?? [:]
        if all[step.rawValue] == nil { all[step.rawValue] = date } else { all[step.rawValue] = nil }
        steps = all
    }
}

// MARK: - Why a flight left late

/// The usual reasons at a small station. Each one names the IATA delay code it
/// matches (AHM 730), as a starting point: many airlines, American and Delta
/// among them, report with codes of their own.
enum DelayReason: String, CaseIterable, Identifiable {
    case lateInbound, crew, bags, loading, fuel, equipment, passengers, maintenance
    case deicing, weather, snowRemoval, airTraffic, paperwork, security

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lateInbound: return "Aircraft arrived late"
        case .crew: return "Waiting for crew"
        case .bags: return "Late bags"
        case .loading: return "Loading or unloading"
        case .fuel: return "Fueling"
        case .equipment: return "Tug or ground equipment"
        case .passengers: return "Boarding or passengers"
        case .maintenance: return "Maintenance"
        case .deicing: return "De-icing"
        case .weather: return "Weather"
        case .snowRemoval: return "Snow removal"
        case .airTraffic: return "Air traffic control"
        case .paperwork: return "Paperwork or load sheet"
        case .security: return "Security"
        }
    }

    var iataCode: String {
        switch self {
        case .lateInbound: return "93"
        case .crew: return "95"
        case .bags: return "18"
        case .loading: return "32"
        case .fuel: return "36"
        case .equipment: return "39"
        case .passengers: return "15"
        case .maintenance: return "41"
        case .deicing: return "75"
        case .weather: return "71"
        case .snowRemoval: return "76"
        case .airTraffic: return "81"
        case .paperwork: return "31"
        case .security: return "85"
        }
    }
}
