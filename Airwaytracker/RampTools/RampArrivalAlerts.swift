//
//  RampArrivalAlerts.swift
//  Airwaytracker
//
//  Heads-up notifications built for ramp work: "AA 5891 lands in 10 min,
//  Gate 3". They cover the arrivals on your shift (and at your gates, if you
//  picked any), plus flights you're tracking, so you don't have to track each
//  flight by hand.
//
//  How it works: every time the board refreshes, the app works out each
//  shift arrival's landing time (live radar and FlightStats times win, same
//  as My Shift) and schedules a local notification for that time minus your
//  lead time. If the landing time moves, the next refresh moves the alert.
//  The alerts are scheduled on the phone, so they still go off with the app
//  closed; they just use the last times the app saw.
//
//  Optional extras, each with its own switch in Shift settings:
//  - "Landing now": a second buzz at touchdown with the gate.
//  - "Gate changes, delays and cancellations": sent as soon as the app sees one.
//  - "Shift summary reminder": a nudge when your shift ends to share the
//    end-of-shift summary.
//
//  Nothing here goes to a server and nothing here is paid.
//

import Foundation
import UserNotifications

@MainActor
enum RampArrivalAlerts {

    // MARK: Settings (UserDefaults keys are also used by @AppStorage in Shift settings)

    static let enabledKey = "rampAlerts.enabled"
    static let leadMinutesKey = "rampAlerts.leadMinutes"
    static let landingNowKey = "rampAlerts.landingNow"
    static let shiftEndKey = "rampAlerts.shiftEndReminder"
    static let changesKey = "rampAlerts.changes"

    static let defaultLeadMinutes = 10
    static let leadChoices = [5, 10, 15, 20, 30]

    /// On by default. Nothing is sent until a shift is set in My Shift.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var leadMinutes: Int {
        let value = UserDefaults.standard.integer(forKey: leadMinutesKey)
        return value > 0 ? value : defaultLeadMinutes
    }

    static var landingNowEnabled: Bool {
        UserDefaults.standard.object(forKey: landingNowKey) as? Bool ?? false
    }

    static var shiftEndReminderEnabled: Bool {
        UserDefaults.standard.object(forKey: shiftEndKey) as? Bool ?? true
    }

    // MARK: Scheduling

    private static let idPrefix = "ramp."
    private static var lastRun: Date?

    /// Re-plan every ramp alert from the latest board. Cheap enough to call on
    /// each refresh; calls closer than 15 seconds apart are skipped unless forced.
    static func reschedule(from fetcher: FlightFetcher, force: Bool = false, now: Date = Date()) {
        if !force, let lastRun, now.timeIntervalSince(lastRun) < 15 { return }
        // Nothing on the board yet (first launch, offline): keep what's scheduled.
        guard !fetcher.arrivals.isEmpty || !fetcher.tomorrowArrivals.isEmpty else { return }
        lastRun = now

        guard isEnabled, let shift = RampShiftShared.load() else {
            cancelAll()
            return
        }

        let trackedIDs = Set(TrackedFlightsStore.shared.myFlights.map(\.id))
        // Flights the person tracks have their own alerts for these.
        sendChanges(in: fetcher, shift: shift, except: trackedIDs, now: now)

        let board = RampBoard.arrivals(from: fetcher, now: now)
        let turns = RampBoard.plannedTurns(
            arrivals: board,
            departures: RampBoard.departures(from: fetcher),
            targetMinutes: TurnaroundShared.targetMinutes
        )
        let arrivals = RampBoard.shiftArrivals(
            board,
            shift: shift,
            trackedIDs: trackedIDs,
            now: now
        )

        var plans: [Plan] = []
        let lead = TimeInterval(leadMinutes * 60)

        for arrival in arrivals {
            guard arrival.stage != .cancelled,
                  let landing = arrival.landingTime,
                  landing > now else { continue }

            plans.append(Plan(
                id: "\(idPrefix)soon.\(arrival.id)",
                fireDate: landing.addingTimeInterval(-lead),
                // Still worth a late heads-up if it's at least 2 minutes out.
                lateUntil: landing.addingTimeInterval(-120),
                content: { fireDate in Self.soonContent(for: arrival, turn: turns[arrival.id], landing: landing, at: fireDate) }
            ))

            if landingNowEnabled {
                plans.append(Plan(
                    id: "\(idPrefix)landing.\(arrival.id)",
                    fireDate: landing,
                    lateUntil: landing.addingTimeInterval(90),
                    content: { _ in Self.landingContent(for: arrival) }
                ))
            }
        }

        if shiftEndReminderEnabled {
            let window = shift.window(around: now)
            let end = window.end
            let endKey = Self.dayKey(end)
            plans.append(Plan(
                id: "\(idPrefix)shiftEnd.\(endKey)",
                fireDate: end,
                lateUntil: end,
                content: { _ in Self.shiftEndContent(shift: shift) }
            ))
        }

        apply(plans, now: now)
    }

    /// Remove every ramp alert that hasn't gone off yet.
    static func cancelAll() {
        let store = loadStore()
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: Array(store.keys))
        saveStore([:])
    }

    // MARK: Plans

    private struct Plan {
        let id: String
        let fireDate: Date
        /// If the fire date already passed, still send right away until this time.
        let lateUntil: Date
        let content: (Date) -> UNMutableNotificationContent
    }

    private static func apply(_ plans: [Plan], now: Date) {
        let center = UNUserNotificationCenter.current()
        var store = loadStore()
        let wanted = Set(plans.map(\.id))

        // Flights that left the shift, got cancelled, or landed: drop their pending alerts.
        let stale = store.filter { !wanted.contains($0.key) && $0.value > now }.map { $0.key }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for id in stale { store[id] = nil }
        }

        for plan in plans {
            // Already went off (or was sent late): never send it twice.
            if let previous = store[plan.id], previous <= now { continue }

            let trigger: UNNotificationTrigger?
            let sendDate: Date
            if plan.fireDate.timeIntervalSince(now) > 5 {
                trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: plan.fireDate.timeIntervalSince(now),
                    repeats: false
                )
                sendDate = plan.fireDate
            } else if now <= plan.lateUntil {
                trigger = nil // deliver now
                sendDate = now
            } else {
                continue
            }

            let request = UNNotificationRequest(
                identifier: plan.id,
                content: plan.content(sendDate),
                trigger: trigger
            )
            // Adding with the same id replaces the pending one, so new times and gates win.
            center.add(request) { error in
                if let error { print("⚠️ Ramp alert failed:", error.localizedDescription) }
            }
            store[plan.id] = sendDate
        }

        saveStore(store)
    }

    // MARK: Changes

    private static let knownKey = "rampAlerts.known.v1"

    static var changesEnabled: Bool {
        UserDefaults.standard.object(forKey: changesKey) as? Bool ?? true
    }

    /// Tells the person when an arrival on their shift changes gate, moves a lot
    /// or is cancelled. An arrival that leaves their gates counts too.
    private static func sendChanges(in fetcher: FlightFetcher, shift: RampShift, except trackedIDs: Set<String>, now: Date) {
        let defaults = UserDefaults.standard
        var known = defaults.data(forKey: knownKey)
            .flatMap { try? JSONDecoder().decode([String: ShiftChanges.Known].self, from: $0) } ?? [:]

        let window = shift.window(around: now)
        let arrivals = RampBoard.arrivals(from: fetcher, now: now).filter { arrival in
            // A delay or a new gate can take an arrival off the shift, which is news too.
            let last = known[arrival.id]
            guard let time = arrival.referenceTime,
                  window.contains(time) || last.map({ window.contains($0.time) }) == true else { return false }
            return shift.coversGate(arrival.gate) || last.map { shift.coversGate($0.gate) } == true
        }
        let changes = ShiftChanges.update(&known, with: arrivals.compactMap { arrival in
            guard let time = arrival.gateTime ?? arrival.referenceTime else { return nil }
            return ShiftChanges.Arrival(
                id: arrival.id,
                gate: arrival.gateLabel == nil ? nil : arrival.gate.map(TurnaroundShared.normalizedGate),
                time: time,
                isCancelled: arrival.stage == .cancelled,
                isIn: [.landed, .taxiing, .atGate].contains(arrival.stage(at: now))
            )
        }, now: now)
        if let data = try? JSONEncoder().encode(known) { defaults.set(data, forKey: knownKey) }

        guard changesEnabled else { return }
        for arrival in arrivals where !trackedIDs.contains(arrival.id) {
            guard let list = changes[arrival.id] else { continue }
            let request = UNNotificationRequest(
                identifier: "\(idPrefix)change.\(arrival.id)",
                content: changeContent(for: arrival, changes: list),
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request) { error in
                if let error { print("Ramp change alert failed:", error.localizedDescription) }
            }
        }
    }

    private static func changeContent(for arrival: RampArrival, changes: [ShiftChanges.Change]) -> UNMutableNotificationContent {
        let content = baseContent(for: arrival)
        var lines: [String] = []
        for change in changes {
            switch change {
            case .cancelled:
                lines.append("\(arrival.label) is cancelled")
            case .gate(let from, let to):
                lines.append("\(arrival.label) moved to Gate \(to), was Gate \(from)")
            case .time(let minutes):
                let time = arrival.gateTime.map(RampFormat.time) ?? "a new time"
                lines.append("\(arrival.label) now at the gate \(time), \(abs(minutes)) min \(minutes > 0 ? "later" : "earlier")")
            }
        }
        content.title = lines.first ?? arrival.label
        content.body = (lines.dropFirst() + ["From \(arrival.origin)"]).joined(separator: " · ")
        return content
    }

    // MARK: Text

    private static func soonContent(for arrival: RampArrival, turn: PlannedTurn?, landing: Date, at fireDate: Date) -> UNMutableNotificationContent {
        let content = baseContent(for: arrival)
        let minutes = max(1, Int((landing.timeIntervalSince(fireDate) / 60).rounded()))
        let gate = arrival.gateLabel ?? "gate not posted yet"
        content.title = "\(arrival.label) lands in \(minutes) min, \(gate)"

        var parts: [String] = ["From \(arrival.origin)"]
        if !arrival.aircraftType.isEmpty { parts.append(arrival.aircraftType) }
        parts.append("touchdown \(RampFormat.time(landing))")
        if let gateTime = arrival.gateTime {
            parts.append("on block about \(RampFormat.time(gateTime))")
        }
        content.body = parts.joined(separator: " · ")
        if let turn {
            content.body += "\nOut as \(turn.label) to \(turn.destination) at \(RampFormat.time(turn.departs))"
            if let ready = turn.readyLate {
                content.body += ". Tight turn, ready about \(RampFormat.time(ready))"
            }
        }
        return content
    }

    private static func landingContent(for arrival: RampArrival) -> UNMutableNotificationContent {
        let content = baseContent(for: arrival)
        content.title = "\(arrival.label) landing now"
        var body = arrival.gateLabel.map { "Heading to \($0)" } ?? "Gate not posted yet"
        if let gateTime = arrival.gateTime {
            body += ", on block about \(RampFormat.time(gateTime))"
        }
        content.body = body + "."
        return content
    }

    private static func shiftEndContent(shift: RampShift) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.threadIdentifier = "ramp.shift"
        content.title = "Shift's done"
        content.body = "Your end-of-shift summary is ready in My Shift. Share it with the crew."
        content.userInfo = ["rampAlert": "shiftEnd"]
        return content
    }

    private static func baseContent(for arrival: RampArrival) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.threadIdentifier = "ramp.arrivals"
        // No "alertKey", so the tracked-flight alert bookkeeping ignores these.
        content.userInfo = ["flightId": arrival.id, "rampAlert": "arrival"]
        return content
    }

    // MARK: Storage

    /// Notification id -> when it was (or will be) delivered.
    private static let storeKey = "rampAlerts.scheduled.v1"

    private static func loadStore() -> [String: Date] {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let store = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
        return store
    }

    private static func saveStore(_ store: [String: Date]) {
        // Anything that went off more than a day ago is done.
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        let trimmed = store.filter { $0.value > cutoff }
        if let data = try? JSONEncoder().encode(trimmed) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = RampShift.bangorTimeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter
    }()

    private static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }
}
