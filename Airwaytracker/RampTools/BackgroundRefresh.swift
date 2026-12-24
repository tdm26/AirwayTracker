//
//  BackgroundRefresh.swift
//  Airwaytracker
//
//  Lets iOS wake the app now and then while it's closed, to fetch the board and
//  move the ramp alerts and widgets to the newest times. Without this, alerts
//  used whatever times the app last saw.
//
//  iOS decides when this runs, based on how often the app is used, battery and
//  signal. It can't be forced, so alerts still work from the last known times.
//

import BackgroundTasks
import Foundation
import UserNotifications

@MainActor
enum BackgroundRefresh {
    /// Must match BGTaskSchedulerPermittedIdentifiers in Info.plist.
    nonisolated static let taskID = "com.DataoWave.Airwaytracker.refresh"

    /// Ask for the next wake-up. Call when the app goes to the background.
    static func schedule(now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = nextDate(after: now)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Normal in the simulator, or with Background App Refresh turned off.
            print("Background refresh not scheduled:", error.localizedDescription)
        }
    }

    /// Every 15 minutes during a shift. Off shift, wait until just before the
    /// next one (or 2 hours, whichever is sooner) to save battery.
    private static func nextDate(after now: Date) -> Date {
        let soon = now.addingTimeInterval(15 * 60)
        guard let shift = RampShiftShared.load() else { return now.addingTimeInterval(60 * 60) }
        let window = shift.window(around: now)
        if window.contains(now) { return soon }
        return max(soon, min(window.start, now.addingTimeInterval(2 * 60 * 60)))
    }

    /// The work itself. iOS allows about 30 seconds.
    static func run() async {
        schedule()

        let fetcher = FlightFetcher.shared
        let started = Date()
        fetcher.fetchBGR()

        async let weather: Void = RampWeatherService.shared.refresh()

        // The board download reports back by updating `lastUpdated`.
        while !Task.isCancelled, Date().timeIntervalSince(started) < 18 {
            if let updated = fetcher.lastUpdated, updated >= started { break }
            try? await Task.sleep(for: .milliseconds(300))
        }
        await weather

        RampArrivalAlerts.reschedule(from: fetcher, force: true)
        await RampWeatherAlerts.check()

        // The widget feed waits for the board to settle before it writes.
        try? await Task.sleep(for: .seconds(2))
    }
}

/// One notification per official weather warning that touches your shift.
@MainActor
enum RampWeatherAlerts {
    static let enabledKey = "rampAlerts.weather"
    private static let sentKey = "rampAlerts.weather.sent.v1"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func check(now: Date = Date()) async {
        guard isEnabled, RampArrivalAlerts.isEnabled, let shift = RampShiftShared.load() else { return }

        let window = shift.window(around: now)
        // Only bother people on shift, or within 12 hours of starting.
        guard window.start.timeIntervalSince(now) < 12 * 60 * 60 else { return }

        // Alert name -> when it stops mattering. Kept so each is sent once.
        var sent = (UserDefaults.standard.dictionary(forKey: sentKey) as? [String: Date] ?? [:])
            .filter { $0.value > now }

        for alert in RampWeatherService.shared.alerts where alert.rank >= 2 {
            let starts = alert.starts ?? now
            let ends = alert.ends ?? now.addingTimeInterval(12 * 60 * 60)
            guard starts < window.end, ends > max(window.start, now), sent[alert.event] == nil else { continue }

            let content = UNMutableNotificationContent()
            content.title = alert.event
            content.body = "Until \(RampFormat.time(ends)). Open My Shift for ramp conditions."
            content.sound = .default
            content.threadIdentifier = "ramp.weather"
            content.userInfo = ["rampAlert": "weather"]
            let request = UNNotificationRequest(
                identifier: "ramp.weather.\(alert.event)", content: content, trigger: nil
            )
            do {
                try await UNUserNotificationCenter.current().add(request)
                sent[alert.event] = ends
            } catch {
                print("Weather alert failed:", error.localizedDescription)
            }
        }
        UserDefaults.standard.set(sent, forKey: sentKey)
    }
}
