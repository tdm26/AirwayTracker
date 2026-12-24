//
//  RampShared.swift
//  Airwaytracker (iPhone app) + FlightLiveActivityExtension (widgets)
//
//  Ramp tools data that both the app and the widgets read and write:
//  - Turnarounds: one per gate, from on-block (aircraft parked at the gate)
//    to off-block (pushback). Started and stopped in the app, from Siri, or
//    from the "Off block" button on the Lock Screen / StandBy widget.
//  - Your shift: start and end time, and optionally the gates you work.
//
//  Everything is saved on the phone in the shared App Group. Nothing goes to
//  a server and nothing here costs money.
//
//  Target membership: Airwaytracker AND FlightLiveActivityExtensionExtension.
//  Foundation + WidgetKit only.
//

import Foundation
import WidgetKit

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

    var gateLabel: String {
        let raw = gate.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.uppercased().hasPrefix("GATE") ? raw : "Gate \(raw)"
    }
}

/// Saved turnarounds. Reads and writes go straight to the App Group, so the app,
/// Siri and the widget button all see the same list.
enum TurnaroundShared {
    static let appGroupID = NextArrivalsWidgetShared.appGroupID
    /// WidgetKit `kind` of the Ramp widget.
    static let widgetKind = "RampTurnaroundWidget"
    /// Typical BGR regional turn. Changeable in the app.
    static let defaultTargetMinutes = 40

    private static let storageKey = "ramp.turnarounds.v1"
    private static let targetKey = "ramp.turnaroundTargetMinutes"
    /// Finished turns older than this are dropped.
    private static let keepFor: TimeInterval = 3 * 24 * 60 * 60

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static func load() -> [TurnaroundRecord] {
        guard let data = defaults.data(forKey: storageKey),
              let records = try? JSONDecoder().decode([TurnaroundRecord].self, from: data)
        else { return [] }
        return records
    }

    static func save(_ records: [TurnaroundRecord]) {
        let cutoff = Date().addingTimeInterval(-keepFor)
        let kept = records
            .filter { $0.isActive || ($0.offBlock ?? .distantFuture) > cutoff }
            .sorted { $0.onBlock > $1.onBlock }
        guard let data = try? JSONEncoder().encode(kept) else { return }
        defaults.set(data, forKey: storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    static var targetMinutes: Int {
        get {
            let value = defaults.integer(forKey: targetKey)
            return value > 0 ? value : defaultTargetMinutes
        }
        set { defaults.set(max(5, min(newValue, 240)), forKey: targetKey) }
    }

    static func active() -> [TurnaroundRecord] {
        load().filter(\.isActive).sorted { $0.onBlock < $1.onBlock }
    }

    static func activeTurn(atGate gate: String) -> TurnaroundRecord? {
        let key = normalizedGate(gate)
        return load().first { $0.isActive && normalizedGate($0.gate) == key }
    }

    /// Start a turn. If one is already running at that gate, it is returned unchanged.
    @discardableResult
    static func start(
        gate: String,
        arrivalFlight: String? = nil,
        departureFlight: String? = nil,
        scheduledDeparture: Date? = nil,
        at date: Date = Date()
    ) -> TurnaroundRecord {
        var records = load()
        let key = normalizedGate(gate)
        if let running = records.first(where: { $0.isActive && normalizedGate($0.gate) == key }) {
            return running
        }
        let record = TurnaroundRecord(
            gate: key,
            arrivalFlight: arrivalFlight,
            departureFlight: departureFlight,
            scheduledDeparture: scheduledDeparture,
            onBlock: date,
            offBlock: nil,
            targetMinutes: targetMinutes
        )
        records.append(record)
        save(records)
        return record
    }

    /// Off-block a running turn. Returns the finished record, or nil if none was running.
    @discardableResult
    static func finish(id: UUID, at date: Date = Date()) -> TurnaroundRecord? {
        var records = load()
        guard let index = records.firstIndex(where: { $0.id == id && $0.isActive }) else { return nil }
        records[index].offBlock = max(date, records[index].onBlock)
        let finished = records[index]
        save(records)
        return finished
    }

    @discardableResult
    static func finish(gate: String, at date: Date = Date()) -> TurnaroundRecord? {
        guard let running = activeTurn(atGate: gate) else { return nil }
        return finish(id: running.id, at: date)
    }

    static func update(_ record: TurnaroundRecord) {
        var records = load()
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index] = record
        save(records)
    }

    static func delete(id: UUID) {
        save(load().filter { $0.id != id })
    }

    /// "Gate 3" / "gate 3" / " 3 " -> "3"
    static func normalizedGate(_ gate: String) -> String { RampShift.normalizedGate(gate) }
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

// MARK: - Shift (the shift itself is in RampShift.swift)

enum RampShiftShared {
    private static let storageKey = "ramp.shift.v1"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: NextArrivalsWidgetShared.appGroupID) ?? .standard
    }

    /// Nil until the person sets their shift in the app.
    static func load() -> RampShift? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(RampShift.self, from: data)
    }

    static func save(_ shift: RampShift) {
        guard let data = try? JSONEncoder().encode(shift) else { return }
        defaults.set(data, forKey: storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: TurnaroundShared.widgetKind)
    }
}

// MARK: - Shared formatting

enum RampFormat {
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = RampShift.bangorTimeZone
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    /// "9:42 PM" in Bangor time.
    static func time(_ date: Date) -> String { clock.string(from: date) }

    /// "42 min", "1 hr 5 min"
    static func duration(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int((interval / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    /// Spoken/plain countdown: "in 12 minutes", "12 minutes ago", "now".
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded())
        if minutes == 0 { return "now" }
        let amount = abs(minutes)
        let text: String
        if amount < 60 {
            text = amount == 1 ? "1 minute" : "\(amount) minutes"
        } else {
            let hours = amount / 60
            let rest = amount % 60
            let hourText = hours == 1 ? "1 hour" : "\(hours) hours"
            text = rest == 0 ? hourText : "\(hourText) \(rest) minutes"
        }
        return minutes > 0 ? "in \(text)" : "\(text) ago"
    }
}
