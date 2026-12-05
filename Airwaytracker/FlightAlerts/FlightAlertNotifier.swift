//
//  FlightAlertNotifier.swift
//  Airwaytracker
//
//  Plain notifications for a tracked flight: took off, landed, delayed,
//  cancelled. They work without a Live Activity (turned off in Settings,
//  swiped away, or never started), so anyone who taps Track gets told about
//  the moments that matter without having to watch the app.
//
//  The app sends these itself while it's open or was just used. For alerts
//  while the phone sits in a pocket for hours, the server in /functions sends
//  the same alerts as push notifications (see functions/README.md). Both use
//  the same notification id, so you don't get the same alert twice.
//

import Foundation
import UserNotifications
import FirebaseAuth
import FirebaseFirestore

/// What the app knows about a tracked flight right now.
struct FlightAlertInput {
    let id: String               // FlightRowViewModel.trackID, e.g. "AA5891_2026-12-03"
    let flightLabel: String      // "AA 5891"
    let city: String             // "Philadelphia, PA"
    let isArrival: Bool
    let isAirborne: Bool         // arrival: wheels up from the origin
    let hasLanded: Bool          // arrival: on the ground at BGR
    let hasDeparted: Bool        // departure: left BGR
    let isCancelled: Bool
    let scheduledTime: Date?     // board's scheduled time
    let expectedTime: Date?      // board's new time when delayed, otherwise scheduled
}

enum FlightAlertEvent: Equatable {
    case tookOff
    case landed
    case cancelled
    case delayed(minutes: Int)

    /// Short, stable key. Also the end of the notification id and the server's push key.
    var key: String {
        switch self {
        case .tookOff:               return "tookOff"
        case .landed:                return "landed"
        case .cancelled:             return "cancelled"
        case .delayed(let minutes):  return "delay\(minutes)"
        }
    }
}

@MainActor
enum FlightAlertNotifier {

    /// Only alert again when a delay grows by at least this much.
    static let delayStepMinutes = 15

    // MARK: Settings

    private static let enabledKey = "flightAlerts.enabled"

    /// One switch for everything. On by default.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    // MARK: Tracking without a Live Activity

    private static let alertsOnlyKey = "flightAlerts.alertsOnlyFlight"

    /// The flight being tracked with notifications only, because Live
    /// Activities are off. One at a time, like Live Activity tracking.
    static var alertsOnlyFlightID: String? {
        get { UserDefaults.standard.string(forKey: alertsOnlyKey) }
        set { UserDefaults.standard.set(newValue, forKey: alertsOnlyKey) }
    }

    // MARK: Checking a flight

    /// Call whenever a tracked flight's status refreshes. Sends a notification
    /// the first time each event happens. Events that were already true when
    /// tracking started are recorded quietly, so tapping Track on a flight
    /// that's already in the air doesn't buzz "Took off".
    static func evaluate(_ input: FlightAlertInput, liveActivityRunning: Bool) {
        guard isEnabled else { return }

        var store = loadStore()
        let isFirstLook = store[input.id] == nil
        var entry = store[input.id] ?? Entry()

        var toSend: [FlightAlertEvent] = []

        func consider(_ event: FlightAlertEvent, when happened: Bool) {
            guard happened, !entry.sent.contains(event.key) else { return }
            entry.sent.append(event.key)
            if !isFirstLook { toSend.append(event) }
        }

        if input.isCancelled {
            consider(.cancelled, when: true)
        } else if input.isArrival {
            consider(.tookOff, when: input.isAirborne || input.hasLanded)
            // The Live Activity already buzzes "Landed", so don't double up.
            if liveActivityRunning && input.hasLanded && !entry.sent.contains(FlightAlertEvent.landed.key) {
                entry.sent.append(FlightAlertEvent.landed.key)
            } else {
                consider(.landed, when: input.hasLanded)
            }
        } else {
            consider(.tookOff, when: input.hasDeparted)
        }

        // Delays only matter before the flight goes.
        let finished = input.isCancelled || input.hasLanded || input.hasDeparted || (input.isArrival && input.isAirborne)
        if !finished, let minutes = delayMinutes(input), minutes >= delayStepMinutes,
           minutes >= entry.delayMinutes + delayStepMinutes {
            let event = FlightAlertEvent.delayed(minutes: minutes)
            entry.delayMinutes = minutes
            entry.sent.append(event.key)
            if !isFirstLook { toSend.append(event) }
        }

        entry.updated = Date()
        store[input.id] = entry
        saveStore(store)

        for event in toSend {
            post(event, for: input)
        }
        if !toSend.isEmpty || isFirstLook {
            mirrorToAccount(id: input.id, entry: entry)
        }
    }

    /// Called when a push from the server shows up, so the app doesn't send the
    /// same alert again on its own later.
    static func recordRemoteAlert(userInfo: [AnyHashable: Any]) {
        guard let id = userInfo["flightId"] as? String,
              let key = userInfo["alertKey"] as? String else { return }
        var store = loadStore()
        var entry = store[id] ?? Entry()
        if !entry.sent.contains(key) { entry.sent.append(key) }
        if let minutes = Int("\(userInfo["delayMinutes"] ?? "")") {
            entry.delayMinutes = max(entry.delayMinutes, minutes)
        }
        entry.updated = Date()
        store[id] = entry
        saveStore(store)
    }

    /// Forget a flight, so tracking it again starts fresh.
    static func forget(id: String) {
        var store = loadStore()
        store[id] = nil
        saveStore(store)
    }

    // MARK: Notification text

    private static func post(_ event: FlightAlertEvent, for input: FlightAlertInput) {
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.threadIdentifier = input.id
        content.userInfo = ["flightId": input.id, "alertKey": event.key]

        let place = shortCity(input.city)
        switch event {
        case .tookOff:
            if input.isArrival {
                content.title = "\(input.flightLabel) took off"
                content.body = "On its way from \(place) to Bangor."
                    + (input.expectedTime.map { " Due around \(timeText($0))." } ?? "")
            } else {
                content.title = "\(input.flightLabel) departed"
                content.body = "Left Bangor for \(place)."
            }
        case .landed:
            content.title = "\(input.flightLabel) landed"
            content.body = "Arrived in Bangor from \(place)."
        case .cancelled:
            content.title = "\(input.flightLabel) cancelled"
            content.body = input.isArrival
                ? "The flight from \(place) won't be coming in."
                : "The flight to \(place) won't be going out."
        case .delayed(let minutes):
            content.title = "\(input.flightLabel) delayed \(durationText(minutes))"
            let verb = input.isArrival ? "Now due" : "Now leaving"
            content.body = input.expectedTime.map { "\(verb) around \(timeText($0))." } ?? "The board shows a later time."
        }

        // Same id the server uses, so a push and a local alert replace each other.
        let request = UNNotificationRequest(
            identifier: "\(input.id).\(event.key)",
            content: content,
            trigger: nil
        )

        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            // The server's push may already be on screen.
            guard !delivered.contains(where: { $0.request.identifier == request.identifier }) else { return }
            center.add(request) { error in
                if let error { print("⚠️ Flight alert failed:", error.localizedDescription) }
            }
        }
    }

    private static func delayMinutes(_ input: FlightAlertInput) -> Int? {
        guard let scheduled = input.scheduledTime, let expected = input.expectedTime else { return nil }
        let minutes = Int(expected.timeIntervalSince(scheduled) / 60)
        return minutes > 0 ? minutes : nil
    }

    private static func shortCity(_ city: String) -> String {
        let name = city.split(separator: ",").first.map(String.init) ?? city
        return name.trimmingCharacters(in: .whitespaces).isEmpty ? "its origin" : name
    }

    private static func durationText(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) hr" : "\(h) hr \(m) min"
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a"
        return f
    }()

    private static func timeText(_ date: Date) -> String { timeFormatter.string(from: date) }

    // MARK: Account mirror

    /// Tells the server which alerts this phone already sent, so it doesn't
    /// push them again. Silently does nothing when signed out or not synced.
    private static func mirrorToAccount(id: String, entry: Entry) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Firestore.firestore()
            .collection("users").document(uid)
            .collection("trackedFlights").document(id)
            .updateData([
                "alertsSent": FieldValue.arrayUnion(entry.sent),
                "alertDelayMinutes": entry.delayMinutes
            ]) { _ in }
    }

    // MARK: Storage

    private struct Entry: Codable {
        var sent: [String] = []
        var delayMinutes = 0
        var updated = Date()
    }

    private static let storeKey = "flightAlerts.sent.v1"

    private static func loadStore() -> [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let store = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return store
    }

    private static func saveStore(_ store: [String: Entry]) {
        // Flights from more than a few days ago are done.
        let cutoff = Date().addingTimeInterval(-3 * 24 * 3600)
        let trimmed = store.filter { $0.value.updated > cutoff }
        if let data = try? JSONEncoder().encode(trimmed) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }
}
