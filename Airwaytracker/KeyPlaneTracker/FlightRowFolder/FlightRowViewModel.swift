//
//  FlightRowViewModel.swift
//  Airwaytracker
//
//  Created by CodeU on 2/4/26.
//

import Foundation
import SwiftUI
import CoreLocation

final class FlightRowViewModel: ObservableObject {

    // ------------------------------------------------------------
    // MARK: Input
    // ------------------------------------------------------------
    @Published private(set) var flight: Flight
    private static let airportTimeZone = TimeZone(identifier: "America/New_York") ?? .current
    private static let airportCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = airportTimeZone
        return calendar
    }()

    init(flight: Flight) {
        self.flight = flight
    }

    func update(flight: Flight) {
        self.flight = flight
    }

    // ------------------------------------------------------------
    // MARK: Stable Tracking ID
    // ------------------------------------------------------------
    var trackID: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = Self.airportTimeZone
        return "\(shortAirline)\(flight.flightNumber)_\(df.string(from: flight.date))"
    }

    // ------------------------------------------------------------
    // MARK: Airline / Codes
    // ------------------------------------------------------------
    var shortAirline: String {
        let upper = flight.airline.uppercased()
        if upper.contains("AMERICAN") { return "AA" }
        if upper.contains("PIEDMONT") { return "PDT" }
        if upper.contains("ENVOY")    { return "ENY" }
        if upper.contains("DELTA")    { return "DL" }
        if upper.contains("UNITED")   { return "UA" }
        if upper.contains("BREEZE")   { return "MX" }
        return String(upper.prefix(2))
    }

    var flightStatsAirlineCode: String {
        switch shortAirline {
        case "PDT", "ENY": return "AA"
        // Allegiant's board code is cut from its name; its real one is G4.
        case "AL": return "G4"
        default: return shortAirline
        }
    }

    // ------------------------------------------------------------
    // MARK: Terminal Status
    // ------------------------------------------------------------
    func isTerminalStatusForArrival(_ status: String) -> Bool {
        let s = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return s.contains("LANDED") || s.contains("ARRIVED") || s.contains("CANCEL")
    }

    func isTerminalStatusForDeparture(_ status: String) -> Bool {
        let s = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return s.contains("DEPARTED") || s.contains("CANCEL")
    }

    func isTerminalStatus(_ status: String) -> Bool {
        let s = status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return s.contains("LANDED")
            || s.contains("ARRIVED")
            || s.contains("DEPARTED")
            || s.contains("CANCEL")
    }

    // ------------------------------------------------------------
    // MARK: State + Progress Router (Arrival vs Departure)
    // ------------------------------------------------------------
    func state(now: Date) -> ArrivalFlightState {
        flight.isArrival ? arrivalState(at: now) : departureState(at: now)
    }

    func liveProgress(now: Date) -> Double {
        flight.isArrival ? progress(at: now) : departureProgress(at: now)
    }

    /// The board can go on saying "ON TIME" for a flight the airline cancelled,
    /// so its flight page counts too.
    var isCancelled: Bool {
        AirlineCancellations.shared.contains(BangorFlightLookup.key(
            airline: flightStatsAirlineCode, number: flight.flightNumber,
            date: flight.date, isArrival: flight.isArrival
        )) || flight.remarks
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .contains("CANCEL")
    }

    // ------------------------------------------------------------
    // MARK: Right Pill Text (Tracking countdown + fallback remarks)
    // ------------------------------------------------------------
    func rightPillText(now: Date, isTracking: Bool) -> String {
        if isCancelled {
            return "CANCELLED"
        }

        if isTracking {
            if flight.isArrival {
                if let duration = routeDuration(),
                   let window = flightTimeWindow(duration: duration),
                   now < window.end {
                    let mins = max(0, Int(window.end.timeIntervalSince(now) / 60))
                    return mins <= 1 ? "Arriving in 1m" : "Arriving in \(mins)m"
                }
                return "Tracking"
            } else {
                if let window = departureTimeWindow(),
                   now < window.end {
                    let mins = max(0, Int(window.end.timeIntervalSince(now) / 60))
                    return mins <= 1 ? "Departing in 1m" : "Departing in \(mins)m"
                }
                return "Tracking"
            }
        }

        // A landed arrival read "ON TIME" next to its "LANDED" bar because the
        // board's last remark was still the on-time one.
        if flight.isArrival, arrivalState(at: now) == .arrived {
            return "LANDED"
        }

        let r = flight.remarks.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.isEmpty ? "ON TIME" : r
    }

    // ------------------------------------------------------------
    // MARK: Status Color
    // ------------------------------------------------------------
    func statusColor() -> Color {
        let normalized = flight.remarks
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        if normalized.contains("CANCEL") { return AppTheme.danger }

        if let timing = arrivalTiming() {
            let scheduled = timing.scheduled
            if let actualOrEta = timing.actualOrEta {
                if actualOrEta < scheduled { return AppTheme.positive }
                if actualOrEta > scheduled { return AppTheme.warning }
            }
        }

        if normalized.contains("DELAY")    { return AppTheme.warning }
        if normalized.contains("EARLY")    { return AppTheme.positive }
        if normalized.contains("ON TIME")  { return AppTheme.accent }
        if normalized == "IN FLIGHT" || normalized == "LEFT GATE" { return AppTheme.accent }

        if dateWithTime(flight.remarks, on: flight.date) != nil {
            return AppTheme.accent
        }

        return AppTheme.secondaryText
    }

    // ------------------------------------------------------------
    // MARK: Arrival Engine (your current logic)
    // ------------------------------------------------------------
    private func arrivalTiming() -> (scheduled: Date, actualOrEta: Date?)? {
        guard let scheduled = dateWithTime(flight.time, on: flight.date) else { return nil }
        guard let parsed = dateWithTime(flight.remarks, on: flight.date) else { return (scheduled, nil) }

        let now = Date()

        if parsed > now { return (scheduled, parsed) }
        if parsed > scheduled { return (scheduled, parsed) }

        let diff = scheduled.timeIntervalSince(parsed)
        if diff > 0 && diff <= 6 * 3600 { return (scheduled, parsed) }
        if diff > 6 * 3600 { return (scheduled, parsed.addingTimeInterval(24 * 3600)) }

        return (scheduled, parsed)
    }

    func arrivalTargetDate() -> Date? {
        guard let timing = arrivalTiming() else { return nil }
        return timing.actualOrEta ?? timing.scheduled
    }

    /// Takeoff at one end to the gate at the other.
    func routeDuration() -> TimeInterval? {
        if let usual = usualRoute, let air = usual.airMinutes, let taxiIn = usual.taxiInMinutes {
            return TimeInterval((air + taxiIn) * 60)
        }
        return RampRouteEstimator.estimatedDuration(
            origin: originAirport,
            destination: RampAirportDirectory.airport(code: "BGR"),
            aircraftType: flight.aircraftType
        )
    }

    func flightTimeWindow(duration: TimeInterval) -> (start: Date, end: Date)? {
        guard let timing = arrivalTiming() else { return nil }
        let end = timing.actualOrEta ?? timing.scheduled
        let start = end.addingTimeInterval(-duration)
        if start > end { return nil }
        return (start, end)
    }

    private func arrivalState(at now: Date) -> ArrivalFlightState {
        guard flight.isArrival else { return .arrived }
        if isCancelled { return .cancelled }

        guard let duration = routeDuration(),
              let window = flightTimeWindow(duration: duration) else {
            return .notDeparted
        }

        if now < window.start { return .notDeparted }
        if now >= window.end  { return boardSaysStillComing(at: now) ? .inFlight : .arrived }

        let prog = now.timeIntervalSince(window.start) / window.end.timeIntervalSince(window.start)
        if prog >= 0.999 { return .arrived }

        return .inFlight
    }

    private func boardSaysStillComing(at now: Date) -> Bool {
        BangorBoard.saysStillComing(
            remarks: flight.remarks, scheduled: dateWithTime(flight.time, on: flight.date), now: now
        )
    }

    private func progress(at now: Date) -> Double {
        if isCancelled { return 0 }
        guard let duration = routeDuration(),
              let window = flightTimeWindow(duration: duration) else { return 0 }

        if now < window.start { return 0 }
        if now >= window.end  { return 1 }

        return now.timeIntervalSince(window.start) / window.end.timeIntervalSince(window.start)
    }

    private func arrivingIn(at now: Date) -> String {
        guard let duration = routeDuration(),
              let window = flightTimeWindow(duration: duration) else { return "–" }

        if now >= window.end { return boardSaysStillComing(at: now) ? "Arriving soon" : "Arrived" }
        let mins = Int(window.end.timeIntervalSince(now) / 60)
        return "Arriving in \(mins)m"
    }

    func stateTextForArrival(state: ArrivalFlightState, now: Date) -> String {
        switch state {
        case .notDeparted:
            return flight.remarks.isEmpty ? "Scheduled" : flight.remarks
        case .inFlight:
            return arrivingIn(at: now)
        case .arrived:
            return "Landed"
        case .cancelled:
            return "CANCELLED"
        }
    }

    // ------------------------------------------------------------
    // MARK: Departure Engine (your current logic)
    // ------------------------------------------------------------
    /// Departure time to count down to: the board's new time when the flight is
    /// delayed (remarks like "11:45P"), otherwise the scheduled time. Previously a
    /// delayed flight flipped to "Departed" as soon as its original time passed.
    func expectedDepartureDate() -> Date? {
        guard let sched = dateWithTime(flight.time, on: flight.date) else { return nil }
        guard let revised = dateWithTime(flight.remarks, on: flight.date) else { return sched }

        // Handle a delay that crosses midnight (sched 11:30P, remarks 12:15A).
        var adjusted = revised
        if sched.timeIntervalSince(adjusted) > 12 * 3600 {
            adjusted = adjusted.addingTimeInterval(24 * 3600)
        }
        return adjusted > sched ? adjusted : sched
    }

    func departureTimeWindow() -> (start: Date, end: Date)? {
        guard let end = expectedDepartureDate() else { return nil }
        let start = end.addingTimeInterval(-45 * 60)
        return (start, end)
    }

    private func departureState(at now: Date) -> ArrivalFlightState {
        guard !flight.isArrival else { return .arrived }
        if isCancelled { return .cancelled }
        guard let window = departureTimeWindow() else { return .notDeparted }

        if now < window.start { return .notDeparted }
        if now >= window.end  { return .arrived }
        return .inFlight
    }

    private func departureProgress(at now: Date) -> Double {
        if isCancelled { return 0 }
        guard let window = departureTimeWindow() else { return 0 }
        if now < window.start { return 0 }
        if now >= window.end  { return 1 }
        return now.timeIntervalSince(window.start) / window.end.timeIntervalSince(window.start)
    }

    private func departsInText(at now: Date) -> String {
        guard let sched = expectedDepartureDate() else { return "Scheduled" }
        if now >= sched { return "Departed" }
        let mins = Int(sched.timeIntervalSince(now) / 60)
        return "Departs in \(max(mins, 0))m"
    }

    func stateTextForDeparture(state: ArrivalFlightState, now: Date) -> String {
        switch state {
        case .notDeparted:
            return flight.remarks.isEmpty ? "Scheduled" : flight.remarks
        case .inFlight:
            return departsInText(at: now)
        case .arrived:
            return "Departed"
        case .cancelled:
            return "CANCELLED"
        }
    }

    // ------------------------------------------------------------
    // MARK: Live Matching Window
    // ------------------------------------------------------------
    /// Whether live ADS-B data could belong to this row right now. Flight numbers
    /// repeat every day, so without this check tomorrow's AA5891 row would pick up
    /// tonight's AA5891 aircraft and show it as "Landed".
    func isWithinLiveTrackingWindow(now: Date) -> Bool {
        if flight.isArrival {
            guard let target = arrivalTargetDate() else { return true }
            let duration = routeDuration() ?? 3 * 3600
            // From shortly before it should leave the origin until a bit after it lands.
            let opens = target.addingTimeInterval(-(duration + 2 * 3600))
            let closes = target.addingTimeInterval(2 * 3600)
            return now >= opens && now <= closes
        } else {
            guard let departure = expectedDepartureDate() else { return true }
            // From when the inbound aircraft is on the ground here until it's well gone.
            let opens = departure.addingTimeInterval(-3 * 3600)
            let closes = departure.addingTimeInterval(2 * 3600)
            return now >= opens && now <= closes
        }
    }

    // ------------------------------------------------------------
    // MARK: Origin Code
    // ------------------------------------------------------------
    private var originAirport: RampAirportProfile? {
        RampAirportDirectory.match(for: flight.city)
    }

    func originCode() -> String {
        originAirport?.code ?? "—"
    }

    /// How flights between Bangor and the other airport usually run.
    var usualRoute: RouteHistory.Record? {
        RouteHistory.shared?.route(otherAirport: originCode(), isArrival: flight.isArrival)
    }

    /// "On time 78% of the time, usually 16 min early": this flight over the
    /// past year, or its whole route when the flight number is too new.
    var usualPunctuality: String? {
        let own = RouteHistory.shared?.flight(
            carrier: flightStatsAirlineCode, number: flight.flightNumber,
            otherAirport: originCode(), isArrival: flight.isArrival
        )
        guard let record = own ?? usualRoute else { return nil }
        var text = String(localized: "On time \(record.onTimePercent)% of the time")
        if let delay = record.typicalDelay, abs(delay) >= 5 {
            text += delay > 0
                ? String(localized: ", usually \(delay) min late")
                : String(localized: ", usually \(-delay) min early")
        }
        return text
    }

    func originCoordinate() -> CLLocationCoordinate2D? {
        originAirport?.coordinate
    }

    // ------------------------------------------------------------
    // MARK: Date Parsing Utility (unchanged)
    // ------------------------------------------------------------
    func dateWithTime(_ timeString: String, on baseDate: Date) -> Date? {
        var trimmed = timeString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        if trimmed.rangeOfCharacter(from: .decimalDigits) == nil { return nil }

        if trimmed.hasSuffix("A") { trimmed += "M" }
        if trimmed.hasSuffix("P") { trimmed += "M" }

        if !trimmed.hasSuffix("AM") && !trimmed.hasSuffix("PM") {
            if let scheduled = dateWithTime(flight.time, on: baseDate) {
                let schedHour = Self.airportCalendar.component(.hour, from: scheduled)
                trimmed += (schedHour >= 12 ? "PM" : "AM")
            } else {
                trimmed += "PM"
            }
        }

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        dayFormatter.locale = .init(identifier: "en_US_POSIX")
        dayFormatter.timeZone = Self.airportTimeZone

        let dateTimeFormatter = DateFormatter()
        dateTimeFormatter.dateFormat = "yyyy-MM-dd h:mma"
        dateTimeFormatter.locale = .init(identifier: "en_US_POSIX")
        dateTimeFormatter.timeZone = Self.airportTimeZone

        let dayString = dayFormatter.string(from: baseDate)
        let fullString = "\(dayString) \(trimmed)"

        return dateTimeFormatter.date(from: fullString)
    }
}

private struct RampAirportProfile {
    let code: String
    let keywords: [String]
    let coordinate: CLLocationCoordinate2D
}

private enum RampAirportDirectory {
    private static let airports: [RampAirportProfile] = [
        .init(code: "BGR", keywords: ["BANGOR", "BGR"], coordinate: .init(latitude: 44.8074, longitude: -68.8281)),
        .init(code: "PHL", keywords: ["PHILADELPHIA", "PHL"], coordinate: .init(latitude: 39.8744, longitude: -75.2424)),
        .init(code: "DCA", keywords: ["WASHINGTON", "NATIONAL", "REAGAN", "DCA"], coordinate: .init(latitude: 38.8512, longitude: -77.0402)),
        .init(code: "IAD", keywords: ["DULLES", "IAD"], coordinate: .init(latitude: 38.9531, longitude: -77.4565)),
        .init(code: "CLT", keywords: ["CHARLOTTE", "CLT"], coordinate: .init(latitude: 35.2140, longitude: -80.9431)),
        .init(code: "ORD", keywords: ["CHICAGO", "O'HARE", "OHARE", "ORD"], coordinate: .init(latitude: 41.9742, longitude: -87.9073)),
        .init(code: "JFK", keywords: ["JOHN F KENNEDY", "JFK"], coordinate: .init(latitude: 40.6413, longitude: -73.7781)),
        .init(code: "LGA", keywords: ["LA GUARDIA", "LAGUARDIA", "LGA"], coordinate: .init(latitude: 40.7769, longitude: -73.8740)),
        .init(code: "BOS", keywords: ["BOSTON", "LOGAN", "BOS"], coordinate: .init(latitude: 42.3656, longitude: -71.0096)),
        .init(code: "EWR", keywords: ["NEWARK", "EWR"], coordinate: .init(latitude: 40.6895, longitude: -74.1745)),
        .init(code: "ATL", keywords: ["ATLANTA", "ATL"], coordinate: .init(latitude: 33.6407, longitude: -84.4277)),
        .init(code: "DTW", keywords: ["DETROIT", "DTW"], coordinate: .init(latitude: 42.2162, longitude: -83.3554)),
        .init(code: "DFW", keywords: ["DALLAS", "FORT WORTH", "DFW"], coordinate: .init(latitude: 32.8998, longitude: -97.0403)),
        .init(code: "MIA", keywords: ["MIAMI", "MIA"], coordinate: .init(latitude: 25.7959, longitude: -80.2870)),
        .init(code: "MSP", keywords: ["MINNEAPOLIS", "SAINT PAUL", "ST PAUL", "MSP"], coordinate: .init(latitude: 44.8848, longitude: -93.2223))
    ]

    static func airport(code: String) -> RampAirportProfile? {
        let normalized = normalize(code)
        return airports.first { $0.code == normalized }
    }

    static func match(for locationText: String) -> RampAirportProfile? {
        let normalized = normalize(locationText)

        if let airport = airport(code: normalized) {
            return airport
        }

        return airports.first { profile in
            profile.keywords.contains { normalized.contains($0) }
        }
    }

    private static func normalize(_ value: String) -> String {
        value
            .uppercased()
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "(", with: " ")
            .replacingOccurrences(of: ")", with: " ")
            .replacingOccurrences(of: "'", with: "")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

private enum RampRouteEstimator {
    private static let fixedDurations: [String: TimeInterval] = [
        "PHL-BGR": 77 * 60,
        "DCA-BGR": 112 * 60,
        "IAD-BGR": 120 * 60,
        "CLT-BGR": 143 * 60,
        "ORD-BGR": 142 * 60,
        "JFK-BGR": 83 * 60,
        "LGA-BGR": 86 * 60,
        "BOS-BGR": 55 * 60,
        "EWR-BGR": 95 * 60,
        "ATL-BGR": 164 * 60,
        "DTW-BGR": 126 * 60,
        "DFW-BGR": 236 * 60,
        "MIA-BGR": 223 * 60,
        "MSP-BGR": 190 * 60
    ]

    static func estimatedDuration(
        origin: RampAirportProfile?,
        destination: RampAirportProfile?,
        aircraftType: String
    ) -> TimeInterval? {
        guard let origin, let destination else { return nil }

        let directKey = "\(origin.code)-\(destination.code)"
        if let fixed = fixedDurations[directKey] {
            return fixed
        }

        let reverseKey = "\(destination.code)-\(origin.code)"
        if let fixed = fixedDurations[reverseKey] {
            return fixed
        }

        let distanceMeters = CLLocation(
            latitude: origin.coordinate.latitude,
            longitude: origin.coordinate.longitude
        )
        .distance(
            from: CLLocation(
                latitude: destination.coordinate.latitude,
                longitude: destination.coordinate.longitude
            )
        )

        let distanceNM = max(distanceMeters / 1852, 1)
        let speedKnots = cruiseSpeedKnots(for: aircraftType)
        let blockBuffer = bufferMinutes(for: aircraftType) * 60

        // Heuristic fallback for routes we have not profiled yet.
        let estimated = (distanceNM / speedKnots) * 3600 + blockBuffer
        return min(max(estimated, 40 * 60), 6 * 3600)
    }

    private static func cruiseSpeedKnots(for aircraftType: String) -> Double {
        switch AircraftFetcher.normalize(aircraftType) {
        case "AT76", "DH8D":
            return 280
        case "E145", "E170", "E175", "E190", "E195", "CRJ550", "CRJ700", "CRJ900":
            return 410
        case "A319", "A320", "A321", "A220", "B737", "B738", "B39M":
            return 440
        case "A330", "A350", "B767", "B777", "B787":
            return 470
        default:
            return 420
        }
    }

    private static func bufferMinutes(for aircraftType: String) -> Double {
        switch AircraftFetcher.normalize(aircraftType) {
        case "AT76", "DH8D":
            return 18
        case "E145", "E170", "E175", "E190", "E195", "CRJ550", "CRJ700", "CRJ900":
            return 24
        case "A319", "A320", "A321", "A220", "B737", "B738", "B39M":
            return 26
        case "A330", "A350", "B767", "B777", "B787":
            return 32
        default:
            return 25
        }
    }
}

// ============================================================
// MARK: - Ramp arrival planner
// ============================================================
//
// Turns whatever we know about an inbound flight into what a ramp agent needs:
// which stage it's in (10 min out, final, landed, taxiing to gate N), when it
// touches down, when it'll be at the gate, and which way it's coming in from.
// Times come from the best source available, in this order:
//   1. Live radar (ADS-B position, speed and distance to BGR)
//   2. What radar last saw: a landing, or the last good landing time
//   3. FlightStats estimated runway / gate arrival
//   4. The arrivals board's revised time, then the scheduled time

enum RampTimeSource: String {
    case live = "Live radar"
    case lastRadar = "Last radar contact"
    case flightStats = "FlightStats"
    case board = "Arrivals board"
    case schedule = "Schedule"
}

/// Live-radar input, already worked out by the flight card.
struct RampLiveInput {
    enum Phase {
        case enroute, approach, finalApproach, landing, landed, stale
    }

    let phase: Phase
    let etaMinutes: Int?
    let coordinate: CLLocationCoordinate2D
    let trackDegrees: Double?
    let groundSpeedKnots: Double?
    let landedAt: Date?
    /// Seconds left to the gate while taxiing (0 = at the gate), nil if unknown.
    let taxiSecondsRemaining: Double?
}

struct RampArrivalSnapshot: Equatable {
    let stage: ArrivalStage
    let landingTime: Date?
    let gateTime: Date?
    let approachFrom: String?
    let runway: String?
    let runwayConfirmed: Bool
    let gate: String?
    let source: RampTimeSource
    /// Short text for the status pill and the Live Activity, e.g. "Lands in 9m".
    let headline: String

    var gateLabel: String { RampArrivalPlanner.gateLabel(gate) }

    /// Changes whenever something the Live Activity shows changes (to the minute).
    var updateKey: String {
        [
            stage.rawValue,
            headline,
            landingTime.map { "\(Int($0.timeIntervalSince1970 / 60))" } ?? "-",
            gateTime.map { "\(Int($0.timeIntervalSince1970 / 60))" } ?? "-",
            approachFrom ?? "-",
            runway ?? "-",
            gate ?? "-",
            source.rawValue
        ].joined(separator: "|")
    }
}

enum RampArrivalPlanner {

    /// Typical BGR runway-to-gate taxi, used until the aircraft is actually taxiing.
    static let typicalTaxi: TimeInterval = 6 * 60
    /// "About 10 minutes out" — a bit of slack so the agent gets the heads-up in time.
    static let approachingWindow: TimeInterval = 12 * 60
    /// Last few minutes before touchdown.
    static let finalWindow: TimeInterval = 4 * 60
    /// The least a late plane is likely to take when no one has a new time for it.
    static let unknownDelay: TimeInterval = 20 * 60

    static func plan(
        now: Date,
        live: RampLiveInput?,
        lastRadar: RadarArrivalEstimate? = nil,
        flightStats: FlightStatsArrivalEstimate?,
        boardTime: Date?,
        boardTimeIsRevised: Bool,
        remarks: String,
        gate: String?,
        isCancelled: Bool,
        isAirborneBySchedule: Bool,
        windDirection: Int?,
        windSpeedKnots: Int?,
        rememberedRunway: (name: String, confirmed: Bool)?
    ) -> RampArrivalSnapshot {

        if isCancelled {
            return RampArrivalSnapshot(
                stage: .cancelled, landingTime: nil, gateTime: nil,
                approachFrom: nil, runway: nil, runwayConfirmed: false,
                gate: gate, source: .schedule, headline: "CANCELLED"
            )
        }

        var stage: ArrivalStage
        var landingTime: Date?
        var gateTime: Date?
        var source: RampTimeSource

        if let live, live.phase != .stale {
            source = .live
            let speed = live.groundSpeedKnots ?? 0

            switch live.phase {
            case .landed:
                landingTime = live.landedAt ?? now
                let sinceTouchdown = now.timeIntervalSince(landingTime ?? now)
                if let taxi = live.taxiSecondsRemaining {
                    gateTime = now.addingTimeInterval(max(taxi, 0))
                    if taxi <= 0 {
                        stage = .atGate
                    } else if speed > 40 || sinceTouchdown < 45 {
                        stage = .landed
                    } else {
                        stage = .taxiing
                    }
                } else {
                    gateTime = (landingTime ?? now).addingTimeInterval(typicalTaxi)
                    stage = (speed > 40 || sinceTouchdown < 45) ? .landed : .taxiing
                }

            case .landing:
                stage = .finalApproach
                landingTime = now

            case .finalApproach:
                stage = .finalApproach
                landingTime = now.addingTimeInterval(TimeInterval(max(live.etaMinutes ?? 1, 1) * 60))

            case .approach:
                stage = .approaching
                landingTime = now.addingTimeInterval(TimeInterval(max(live.etaMinutes ?? 5, 1) * 60))

            case .enroute, .stale:
                let eta = live.etaMinutes.map { TimeInterval($0 * 60) }
                landingTime = eta.map { now.addingTimeInterval($0) }
                if let eta, eta <= approachingWindow {
                    stage = .approaching
                } else {
                    stage = .enroute
                }
            }

            if gateTime == nil, let landingTime {
                gateTime = landingTime.addingTimeInterval(typicalTaxi)
            }
        } else if case .landed(let touchdown, let seen)? = lastRadar,
                  seen || flightStats?.isActual != true {
            // Many planes switch their transponder off at the gate, so losing
            // one after it landed means it's parked.
            source = seen ? .live : .lastRadar
            landingTime = touchdown
            let parkedAt = touchdown.addingTimeInterval(typicalTaxi)
            gateTime = parkedAt
            stage = now < parkedAt ? .taxiing : .atGate
        } else if case .expected(let landing)? = lastRadar,
                  flightStats?.isActual != true,
                  !remarks.uppercased().contains("LANDED"), !remarks.uppercased().contains("ARRIVED") {
            source = .lastRadar
            landingTime = landing
            gateTime = landing.addingTimeInterval(typicalTaxi)
            let remaining = landing.timeIntervalSince(now)
            if remaining <= finalWindow {
                stage = .finalApproach
            } else if remaining <= approachingWindow {
                stage = .approaching
            } else {
                stage = .enroute
            }
        } else {
            // No usable live position: estimate from the published times.
            if let fs = flightStats, isPlausible(fs.time, near: boardTime) {
                source = .flightStats
                if fs.isRunwayTime {
                    landingTime = fs.time
                    gateTime = fs.time.addingTimeInterval(typicalTaxi)
                } else {
                    gateTime = fs.time
                    landingTime = fs.time.addingTimeInterval(-typicalTaxi)
                }
            } else if let boardTime {
                // Airline boards show gate (in-block) times.
                source = boardTimeIsRevised ? .board : .schedule
                gateTime = boardTime
                landingTime = boardTime.addingTimeInterval(-typicalTaxi)
            } else {
                source = .schedule
            }

            // Radar still sees it on the ground at its origin, so a published
            // time earlier than it could fly here is out of date.
            var isWaitingAtOrigin = false
            if case .notBefore(let earliest)? = lastRadar {
                isWaitingAtOrigin = true
                if let published = landingTime, earliest.timeIntervalSince(published) > 10 * 60 {
                    source = .lastRadar
                    landingTime = earliest
                    gateTime = earliest.addingTimeInterval(typicalTaxi)
                }
            }

            let upperRemarks = remarks.uppercased()
            if isWaitingAtOrigin {
                stage = .scheduled
            } else if upperRemarks.contains("ARRIVED") || (flightStats?.isActual == true && flightStats?.isRunwayTime == false) {
                stage = .atGate
            } else if upperRemarks.contains("LANDED") || (flightStats?.isActual == true) {
                stage = .landed
            } else if let expected = landingTime {
                let remaining = expected.timeIntervalSince(now)
                if remaining <= 0, BangorBoard.saysStillComing(remarks: remarks, scheduled: boardTime, now: now) {
                    // Late with no new time, and radar would see it if it were close.
                    stage = .enroute
                    source = .schedule
                    gateTime = now.addingTimeInterval(unknownDelay + typicalTaxi)
                    landingTime = now.addingTimeInterval(unknownDelay)
                } else if remaining <= 0 {
                    stage = .landed
                } else if remaining <= finalWindow {
                    stage = .finalApproach
                } else if remaining <= approachingWindow {
                    stage = .approaching
                } else {
                    stage = isAirborneBySchedule ? .enroute : .scheduled
                }
            } else {
                stage = .scheduled
            }
        }

        // ── Direction and runway ──
        var approachFrom: String?
        var runway: String?
        var runwayConfirmed = false

        if stage.isAirborne {
            if let live, live.phase != .stale {
                approachFrom = BGRApproachGeometry.compassPoint(
                    BGRApproachGeometry.bearingFromAirport(to: live.coordinate)
                )
                if let aligned = BGRApproachGeometry.runwayAligned(
                    coordinate: live.coordinate,
                    trackDegrees: live.trackDegrees
                ) {
                    runway = aligned.name
                    runwayConfirmed = true
                }
            }
            if runway == nil,
               let windRunway = BGRApproachGeometry.runwayIntoWind(
                   direction: windDirection,
                   speedKnots: windSpeedKnots
               ) {
                runway = windRunway.name
                runwayConfirmed = false
            }
        }
        if runway == nil, let rememberedRunway {
            runway = rememberedRunway.name
            runwayConfirmed = rememberedRunway.confirmed
        }

        let headline = headlineText(
            stage: stage,
            now: now,
            landingTime: landingTime,
            gateTime: gateTime,
            gate: gate,
            isLive: source == .live,
            isTouchingDown: live?.phase == .landing
        )

        return RampArrivalSnapshot(
            stage: stage,
            landingTime: landingTime,
            gateTime: gateTime,
            approachFrom: approachFrom,
            runway: runway,
            runwayConfirmed: runwayConfirmed,
            gate: gate,
            source: source,
            headline: headline
        )
    }

    // MARK: Text

    static func gateLabel(_ gate: String?) -> String {
        guard let raw = gate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, raw != "-" else { return "gate" }
        return raw.uppercased().hasPrefix("GATE") ? raw : "Gate \(raw)"
    }

    static func minutesText(until date: Date?, now: Date) -> String? {
        guard let date else { return nil }
        let minutes = max(1, Int(ceil(date.timeIntervalSince(now) / 60)))
        return "\(minutes)m"
    }

    private static func headlineText(
        stage: ArrivalStage,
        now: Date,
        landingTime: Date?,
        gateTime: Date?,
        gate: String?,
        isLive: Bool,
        isTouchingDown: Bool
    ) -> String {
        let gateName = gateLabel(gate)
        switch stage {
        case .cancelled:
            return "CANCELLED"
        case .scheduled:
            if let due = gateTime ?? landingTime { return "Due \(airportTime(due))" }
            return "Scheduled"
        case .enroute:
            if let m = minutesText(until: landingTime, now: now) { return "Lands in \(m)" }
            return "En route"
        case .approaching:
            if let m = minutesText(until: landingTime, now: now) { return "Approaching • \(m)" }
            return "Approaching"
        case .finalApproach:
            if isTouchingDown { return "Touching down" }
            if let m = minutesText(until: landingTime, now: now) { return "Final • \(m)" }
            return "Final approach"
        case .landed:
            if !isLive, let landingTime { return "Landed ~\(airportTime(landingTime))" }
            if let landingTime { return "Landed \(airportTime(landingTime))" }
            return "Landed"
        case .taxiing:
            if let gateTime, gateTime.timeIntervalSince(now) < 60 { return "Pulling in to \(gateName)" }
            if let m = minutesText(until: gateTime, now: now) { return "To \(gateName) • \(m)" }
            return "Taxiing to \(gateName)"
        case .atGate:
            return gateName == "gate" ? "At gate" : "At \(gateName)"
        }
    }

    static func airportTime(_ date: Date) -> String {
        airportTimeFormatter.string(from: date)
            .replacingOccurrences(of: "AM", with: "A")
            .replacingOccurrences(of: "PM", with: "P")
    }

    private static let airportTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        formatter.dateFormat = "h:mma"
        return formatter
    }()

    /// FlightStats sometimes serves a different day's instance; ignore times
    /// that are nowhere near what the board says.
    private static func isPlausible(_ time: Date, near boardTime: Date?) -> Bool {
        guard let boardTime else { return true }
        return abs(time.timeIntervalSince(boardTime)) < 8 * 3600
    }
}

// ============================================================
// MARK: - BGR approach geometry
// ============================================================

enum BGRApproachGeometry {
    struct Runway {
        let name: String
        /// True course flown when landing on this runway.
        let trueHeading: Double
        let threshold: CLLocationCoordinate2D
    }

    /// Airport reference point.
    static let airport = CLLocationCoordinate2D(latitude: 44.8074444, longitude: -68.8281389)

    /// Runway 15/33 (11,440 ft). Magnetic 150°/330°, variation 16°W.
    /// Thresholds from the FAA data on AirNav.
    static let runways: [Runway] = [
        Runway(name: "15", trueHeading: 134,
               threshold: CLLocationCoordinate2D(latitude: 44.818371, longitude: -68.843931)),
        Runway(name: "33", trueHeading: 314,
               threshold: CLLocationCoordinate2D(latitude: 44.796504, longitude: -68.812323))
    ]

    /// 8-point compass name for a bearing, e.g. 225 → "SW".
    static func compassPoint(_ degrees: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((normalized(degrees) + 22.5) / 45) % 8
        return points[index]
    }

    /// Bearing from the airport out to the aircraft: the side it's coming in from.
    static func bearingFromAirport(to coordinate: CLLocationCoordinate2D) -> Double {
        bearing(from: airport, to: coordinate)
    }

    /// The runway the aircraft is lined up for: within ~20 NM, flying roughly the
    /// runway heading, and sitting out on that runway's extended centerline side.
    static func runwayAligned(coordinate: CLLocationCoordinate2D, trackDegrees: Double?) -> Runway? {
        guard let trackDegrees else { return nil }
        for runway in runways {
            let distanceNM = distanceMeters(from: runway.threshold, to: coordinate) / 1852
            guard distanceNM <= 20 else { continue }
            let headingOff = abs(angleDelta(trackDegrees, runway.trueHeading))
            // Behind the threshold = opposite the landing direction.
            let sideOff = abs(angleDelta(
                bearing(from: runway.threshold, to: coordinate),
                normalized(runway.trueHeading + 180)
            ))
            if headingOff <= 30 && sideOff <= 35 {
                return runway
            }
        }
        return nil
    }

    /// Aircraft land into the wind; with 5 kt or more of wind that tells us the runway.
    static func runwayIntoWind(direction: Int?, speedKnots: Int?) -> Runway? {
        guard let direction, let speedKnots, speedKnots >= 5 else { return nil }
        return runways.min {
            abs(angleDelta(Double(direction), $0.trueHeading)) < abs(angleDelta(Double(direction), $1.trueHeading))
        }
    }

    // MARK: Math

    private static func bearing(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let lat1 = start.latitude * .pi / 180
        let lat2 = end.latitude * .pi / 180
        let dLon = (end.longitude - start.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalized(atan2(y, x) * 180 / .pi)
    }

    private static func distanceMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private static func angleDelta(_ a: Double, _ b: Double) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    private static func normalized(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }
}
