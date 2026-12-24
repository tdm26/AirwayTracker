//
//  TurnaroundStore.swift
//  Airwaytracker
//
//  The app's view of the turnaround timers and your shift. The real data lives
//  in the shared App Group (RampShared.swift), so a turn ended from the Lock
//  Screen widget or from Siri shows up here the next time the app is opened.
//

import Foundation
import SwiftUI

@MainActor
final class TurnaroundStore: ObservableObject {
    static let shared = TurnaroundStore()

    @Published private(set) var records: [TurnaroundRecord] = []
    @Published var targetMinutes: Int = TurnaroundShared.targetMinutes {
        didSet {
            guard targetMinutes != oldValue else { return }
            TurnaroundShared.targetMinutes = targetMinutes
        }
    }
    /// Nil until the person sets their shift.
    @Published var shift: RampShift? = RampShiftShared.load() {
        didSet {
            guard !isReloading, shift != oldValue, let shift else { return }
            RampShiftShared.save(shift)
        }
    }

    /// True while copying saved values in, so they aren't written straight back.
    private var isReloading = false

    private init() {
        reload()
    }

    /// Re-read from the App Group (the widget button or Siri may have changed it).
    func reload() {
        isReloading = true
        defer { isReloading = false }
        records = TurnaroundShared.load()
        targetMinutes = TurnaroundShared.targetMinutes
        let saved = RampShiftShared.load()
        if saved != shift { shift = saved }
    }

    var active: [TurnaroundRecord] {
        records.filter(\.isActive).sorted { $0.onBlock < $1.onBlock }
    }

    /// Finished turns from today (Bangor time), newest first.
    var finishedToday: [TurnaroundRecord] {
        let calendar = RampShift.bangorCalendar
        return records
            .filter { !$0.isActive && calendar.isDateInToday($0.onBlock) }
            .sorted { $0.onBlock > $1.onBlock }
    }

    func activeTurn(atGate gate: String) -> TurnaroundRecord? {
        let key = TurnaroundShared.normalizedGate(gate)
        return records.first { $0.isActive && TurnaroundShared.normalizedGate($0.gate) == key }
    }

    func start(gate: String, arrival: RampArrival?, departure: RampDeparture?, at date: Date = Date()) {
        TurnaroundShared.start(
            gate: gate,
            arrivalFlight: arrival?.label,
            departureFlight: departure?.label,
            scheduledDeparture: departure?.time,
            at: date
        )
        reload()
    }

    func finish(_ record: TurnaroundRecord, at date: Date = Date()) {
        TurnaroundShared.finish(id: record.id, at: date)
        reload()
    }

    /// Put a finished turn back in progress. False if its gate is in use again.
    @discardableResult
    func reopen(_ record: TurnaroundRecord) -> Bool {
        let worked = TurnaroundShared.reopen(id: record.id)
        reload()
        return worked
    }

    func update(_ record: TurnaroundRecord) {
        TurnaroundShared.update(record)
        reload()
    }

    /// Change one saved turn. Starts from the newest saved copy, so ticking a
    /// step can't undo an off-block done from the widget or Siri.
    func modify(_ id: UUID, _ change: (inout TurnaroundRecord) -> Void) {
        guard var record = TurnaroundShared.load().first(where: { $0.id == id }) else { return }
        change(&record)
        update(record)
    }

    func delete(_ record: TurnaroundRecord) {
        TurnaroundShared.delete(id: record.id)
        reload()
    }

    /// Average turn time today, for the summary line.
    var averageToday: TimeInterval? {
        let done = finishedToday
        guard !done.isEmpty else { return nil }
        return done.map { $0.elapsed() }.reduce(0, +) / Double(done.count)
    }
}
