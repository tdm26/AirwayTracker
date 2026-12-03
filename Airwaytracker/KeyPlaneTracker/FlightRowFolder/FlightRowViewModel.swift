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

    var isCancelled: Bool {
        flight.remarks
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

        if normalized.contains("CANCEL") { return .red }

        if let timing = arrivalTiming() {
            let scheduled = timing.scheduled
            if let actualOrEta = timing.actualOrEta {
                if actualOrEta < scheduled { return .green }
                if actualOrEta > scheduled { return .orange }
            }
        }

        if normalized.contains("DELAY")    { return .orange }
        if normalized.contains("EARLY")    { return .green }
        if normalized.contains("ON TIME")  { return .blue }

        if dateWithTime(flight.remarks, on: flight.date) != nil {
            return .blue
        }

        return .secondary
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

    func routeDuration() -> TimeInterval? {
        RampRouteEstimator.estimatedDuration(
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
        if now >= window.end  { return .arrived }

        let prog = now.timeIntervalSince(window.start) / window.end.timeIntervalSince(window.start)
        if prog >= 0.999 { return .arrived }

        return .inFlight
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

        if now >= window.end { return "Arrived" }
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
