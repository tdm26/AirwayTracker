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

// MARK: - Saved turnarounds (the record itself is in TurnaroundRecord.swift)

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
    /// Finished turns older than this are dropped. Long enough for the
    /// 30-day history (TurnHistory.swift).
    private static let keepFor: TimeInterval = 31 * 24 * 60 * 60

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

    /// Undo an off-block that was tapped by mistake. Does nothing if another
    /// turn has started at that gate since. Returns whether it worked.
    @discardableResult
    static func reopen(id: UUID) -> Bool {
        var records = load()
        guard let index = records.firstIndex(where: { $0.id == id && !$0.isActive }),
              activeTurn(atGate: records[index].gate) == nil else { return false }
        records[index].offBlock = nil
        save(records)
        return true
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
