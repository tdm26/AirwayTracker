//
//  RampShift.swift
//  Airwaytracker (iPhone app) + FlightLiveActivityExtension (widgets)
//
//  Your shift: hours, days and gates, and which arrivals fall inside it.
//  Foundation only, so LogicTests can check it on any computer.
//

import Foundation

/// The hours you work. A shift can cross midnight (e.g. 8 PM to 4 AM).
struct RampShift: Codable, Equatable {
    /// Minutes after midnight, Bangor time.
    var startMinutes: Int = 4 * 60
    var endMinutes: Int = 12 * 60 + 30
    /// Gates you work. Empty = every gate.
    var gates: [String] = []
    /// Also show arrivals you're tracking even if they fall outside the shift.
    var includeTracked: Bool = true
    /// Weekdays the shift starts on, 1 = Sunday ... 7 = Saturday. Nil or empty =
    /// every day. Optional so shifts saved before this existed still load.
    var workdays: [Int]?

    static let bangorTimeZone = TimeZone(identifier: "America/New_York") ?? .current

    static var bangorCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = bangorTimeZone
        return calendar
    }

    var crossesMidnight: Bool { endMinutes <= startMinutes }

    func worksOn(_ day: Date) -> Bool {
        guard let workdays, !workdays.isEmpty else { return true }
        return workdays.contains(Self.bangorCalendar.component(.weekday, from: day))
    }

    /// The real start and end of the shift that starts on `day`.
    /// Uses clock times, not seconds after midnight, so a 4 AM shift still
    /// starts at 4 AM on the days the clocks change.
    private func hours(startingOn day: Date) -> DateInterval {
        let calendar = Self.bangorCalendar
        func clock(_ minutes: Int, on day: Date) -> Date {
            calendar.date(bySettingHour: (minutes / 60) % 24, minute: minutes % 60, second: 0, of: day)
                ?? calendar.startOfDay(for: day).addingTimeInterval(TimeInterval(minutes * 60))
        }
        let start = clock(startMinutes, on: day)
        let endDay = crossesMidnight ? (calendar.date(byAdding: .day, value: 1, to: day) ?? day) : day
        return DateInterval(start: start, end: max(clock(endMinutes, on: endDay), start))
    }

    /// The shift you're on now, or the next one if you're off.
    /// Arrivals shortly before the shift starts are included (the ramp is
    /// usually set up 30 minutes early), so the window opens 30 minutes early.
    func window(around now: Date = Date()) -> DateInterval {
        let calendar = Self.bangorCalendar
        let today = calendar.startOfDay(for: now)
        // Start with yesterday: an overnight shift may still be running.
        for offset in -1...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today), worksOn(day) else { continue }
            let shift = hours(startingOn: day)
            if now < shift.end {
                return DateInterval(start: shift.start.addingTimeInterval(-30 * 60), end: shift.end)
            }
        }
        let shift = hours(startingOn: today)
        return DateInterval(start: shift.start.addingTimeInterval(-30 * 60), end: shift.end)
    }

    /// Real hours of the shift running at `now`, or of the last one that ended.
    func latest(at now: Date = Date()) -> DateInterval {
        let calendar = Self.bangorCalendar
        let today = calendar.startOfDay(for: now)
        for offset in 0...8 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today), worksOn(day) else { continue }
            let shift = hours(startingOn: day)
            if shift.start <= now { return shift }
        }
        return hours(startingOn: calendar.date(byAdding: .day, value: -1, to: today) ?? today)
    }

    func isOnShift(at now: Date = Date()) -> Bool {
        let shift = window(around: now)
        return now >= shift.start.addingTimeInterval(30 * 60) && now < shift.end
    }

    func coversGate(_ gate: String?) -> Bool {
        guard !gates.isEmpty else { return true }
        guard let gate else { return true } // gate not known yet: keep it, it may be yours
        let key = Self.normalizedGate(gate)
        return gates.contains { Self.normalizedGate($0) == key }
    }

    /// "Gate 3" / "gate 3" / " 3 " -> "3"
    static func normalizedGate(_ gate: String) -> String {
        var value = gate.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.uppercased().hasPrefix("GATE") {
            value = String(value.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value.uppercased()
    }

    /// "4:00 AM – 12:30 PM"
    var hoursText: String {
        "\(Self.clockText(startMinutes)) – \(Self.clockText(endMinutes))"
    }

    static func clockText(_ minutes: Int) -> String {
        let hour24 = (minutes / 60) % 24
        let minute = minutes % 60
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        return String(format: "%d:%02d %@", hour12, minute, hour24 < 12 ? "AM" : "PM")
    }
}
