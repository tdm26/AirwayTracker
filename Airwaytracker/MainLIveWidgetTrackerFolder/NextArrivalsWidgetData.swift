//
//  NextArrivalsWidgetData.swift
//  Airwaytracker
//
//  Shared by the app and the widget extension (target membership: both).
//  The app writes the next BGR arrivals here; the home screen widget reads them.
//

import Foundation

/// One inbound flight as the "Next arrival" widget shows it.
struct NextArrivalItem: Codable, Hashable, Identifiable {
    /// Same id the app uses for tracking, e.g. "AA5891_2026-12-03".
    var id: String
    /// "AA 5891"
    var flightNumber: String
    /// Origin airport code ("PHL") or city when the code is unknown.
    var origin: String
    var stage: ArrivalStage
    /// Touchdown: estimated while airborne, actual once landed.
    var landingTime: Date?
    /// In-block at the gate, estimated or actual.
    var gateTime: Date?
    /// Gate number as known now, e.g. "3". Nil until assigned.
    var gate: String?
    /// "Live radar", "FlightStats", "Arrivals board" or "Schedule".
    var source: String
    /// True when the times come from the aircraft's live position.
    var isLive: Bool
}

/// Everything the widget needs, saved as one blob.
struct NextArrivalsWidgetSnapshot: Codable, Equatable {
    var items: [NextArrivalItem]
    /// When the app last refreshed the arrivals.
    var updatedAt: Date
}

enum NextArrivalsWidgetShared {
    /// Must match the App Group in both targets' entitlements.
    static let appGroupID = "group.com.DataoWave.Airwaytracker"
    /// WidgetKit `kind` of the home screen widget.
    static let widgetKind = "NextArrivalWidget"

    private static let storageKey = "nextArrivals.snapshot.v1"

    /// Shared defaults. Falls back to the app's own defaults if the App Group
    /// isn't set up yet, so nothing crashes (the widget just shows "Open the app").
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static func load() -> NextArrivalsWidgetSnapshot? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(NextArrivalsWidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: NextArrivalsWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

extension NextArrivalItem {

    /// Stage at a given moment. The saved stage is right when the app saved it;
    /// after that the widget moves it along by the clock (final, landed, taxiing,
    /// at gate) so it doesn't sit on "Approaching" for an hour while the app is closed.
    func stage(at date: Date) -> ArrivalStage {
        switch stage {
        case .cancelled, .atGate:
            return stage
        default:
            break
        }

        if let gateTime, date >= gateTime, landingTime.map({ date >= $0 }) ?? true {
            return .atGate
        }
        if let landingTime {
            let remaining = landingTime.timeIntervalSince(date)
            if remaining <= 0 {
                return -remaining < 120 ? .landed : .taxiing
            }
            if remaining <= 4 * 60 { return .finalApproach }
            if remaining <= 12 * 60 { return .approaching }
        }
        // Not close yet by the clock: keep what the app last saw.
        return stage
    }

    /// What the countdown counts to at `date`: touchdown while in the air, the gate after.
    func countdownTarget(at date: Date) -> (label: String, date: Date)? {
        let current = stage(at: date)
        if current.isAirborne, let landingTime, landingTime > date {
            return ("Lands in", landingTime)
        }
        if current == .landed || current == .taxiing, let gateTime, gateTime > date {
            return ("At gate in", gateTime)
        }
        return nil
    }

    /// Times the widget should redraw because the stage changes.
    var stageChangeDates: [Date] {
        var dates: [Date] = []
        if let landingTime {
            dates += [
                landingTime.addingTimeInterval(-60 * 60),
                landingTime.addingTimeInterval(-12 * 60),
                landingTime.addingTimeInterval(-4 * 60),
                landingTime,
                landingTime.addingTimeInterval(120)
            ]
        }
        if let gateTime {
            dates += [gateTime, gateTime.addingTimeInterval(NextArrivalItem.keepAfterGate)]
        }
        return dates
    }

    /// How long an arrived flight stays on the widget after reaching the gate.
    static let keepAfterGate: TimeInterval = 10 * 60

    /// False once the flight has been at the gate a while, or a cancelled flight's time has passed.
    func isRelevant(at date: Date) -> Bool {
        let reference = gateTime ?? landingTime
        switch stage(at: date) {
        case .atGate, .cancelled:
            guard let reference else { return false }
            return date < reference.addingTimeInterval(Self.keepAfterGate)
        default:
            // An old estimate that was never updated: drop it an hour past its time.
            if let reference, date > reference.addingTimeInterval(60 * 60) { return false }
            return true
        }
    }

    var gateText: String? {
        guard let raw = gate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, raw != "-" else { return nil }
        return raw.uppercased().hasPrefix("GATE") ? raw : "Gate \(raw)"
    }

    /// Plain-language stage for everyday users.
    func stageText(at date: Date) -> String {
        let current = stage(at: date)
        switch current {
        case .approaching: return "About 10 min out"
        case .taxiing:     return "Taxiing to \(gateText ?? "gate")"
        case .atGate:      return gateText.map { "At \($0)" } ?? "At the gate"
        default:           return current.title
        }
    }
}
