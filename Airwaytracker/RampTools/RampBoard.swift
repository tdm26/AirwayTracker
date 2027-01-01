//
//  RampBoard.swift
//  Airwaytracker
//
//  Turns the BGR board (FlightFetcher) into what the ramp tools need:
//  each arrival's best landing and gate times, and which departure goes
//  out of the same gate next. Used by My Shift, Turnarounds and Siri.
//

import Foundation

/// One inbound flight as the ramp tools show it.
struct RampArrival: Identifiable, Hashable {
    /// Same id the rest of the app uses for tracking, e.g. "AA5891_2026-12-03".
    let id: String
    /// "AA 5891"
    let label: String
    /// Digits only, "5891", for matching what someone typed or said.
    let flightNumber: String
    /// "PHL", or the city when the code is unknown.
    let origin: String
    /// "Philadelphia, PA"
    let city: String
    let stage: ArrivalStage
    let landingTime: Date?
    let gateTime: Date?
    let gate: String?
    /// "Live radar", "FlightStats", "Arrivals board" or "Schedule".
    let source: String
    let isLive: Bool
    let aircraftType: String

    var gateLabel: String? {
        guard let gate, !gate.isEmpty, gate != "-" else { return nil }
        return "Gate \(gate)"
    }

    /// The time that decides whether it's on your shift: touchdown, else gate.
    var referenceTime: Date? { landingTime ?? gateTime }

    /// Stage moved along by the clock (same rules as the widget).
    func stage(at date: Date) -> ArrivalStage {
        asWidgetItem.stage(at: date)
    }

    func stageText(at date: Date) -> String {
        asWidgetItem.stageText(at: date)
    }

    func countdownTarget(at date: Date) -> (label: String, date: Date)? {
        asWidgetItem.countdownTarget(at: date)
    }

    var asWidgetItem: NextArrivalItem {
        NextArrivalItem(
            id: id, flightNumber: label, origin: origin, stage: stage,
            landingTime: landingTime, gateTime: gateTime, gate: gate,
            source: source, isLive: isLive
        )
    }
}

/// A departure as the turnaround timer needs it.
struct RampDeparture: Identifiable, Hashable {
    let id: String
    let label: String
    let destination: String
    let gate: String?
    /// Scheduled, or the board's new time when delayed.
    let time: Date?
    let isCancelled: Bool
    /// The board says it already went, so it can't be a turn's next flight.
    let hasLeft: Bool
}

enum RampBoard {

    /// Every arrival on the board (today and tomorrow), with the best times we have.
    /// Live radar / FlightStats times the flight cards worked out recently
    /// (saved for the widget) win over the board's own estimate.
    static func arrivals(from fetcher: FlightFetcher, now: Date = Date()) -> [RampArrival] {
        let bestSources = [RampTimeSource.live, .lastRadar, .flightStats].map(\.rawValue)
        let liveByID: [String: NextArrivalItem] = Dictionary(
            (NextArrivalsWidgetShared.load()?.items ?? [])
                .filter { bestSources.contains($0.source) }
                .map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var seen = Set<String>()
        var result: [RampArrival] = []

        for flight in fetcher.arrivals + fetcher.tomorrowArrivals where flight.isArrival {
            let vm = FlightRowViewModel(flight: flight)
            let trackID = vm.trackID
            guard seen.insert(trackID).inserted else { continue }

            let gate = fetcher.rampGate(for: flight)
            let snapshot = RampArrivalPlanner.plan(
                now: now,
                live: nil,
                flightStats: fetcher.flightPage(for: flight)?.arrival,
                boardTime: vm.arrivalTargetDate(),
                boardTimeIsRevised: vm.dateWithTime(flight.remarks, on: flight.date) != nil,
                remarks: flight.remarks,
                gate: gate,
                isCancelled: vm.isCancelled,
                isAirborneBySchedule: vm.state(now: now) == .inFlight,
                windDirection: nil,
                windSpeedKnots: nil,
                rememberedRunway: nil
            )

            let code = vm.originCode()
            let origin = code == "—" ? shortCity(flight.city) : code
            let label = "\(vm.shortAirline) \(flight.flightNumber)"

            if let live = liveByID[trackID] {
                result.append(RampArrival(
                    id: trackID, label: label, flightNumber: digits(flight.flightNumber),
                    origin: origin, city: flight.city, stage: live.stage,
                    landingTime: live.landingTime, gateTime: live.gateTime,
                    gate: live.gate ?? gate, source: live.source, isLive: live.isLive,
                    aircraftType: flight.aircraftType
                ))
            } else {
                result.append(RampArrival(
                    id: trackID, label: label, flightNumber: digits(flight.flightNumber),
                    origin: origin, city: flight.city, stage: snapshot.stage,
                    landingTime: snapshot.landingTime, gateTime: snapshot.gateTime,
                    gate: snapshot.gate, source: snapshot.source.rawValue,
                    isLive: false, aircraftType: flight.aircraftType
                ))
            }
        }

        return result.sorted {
            ($0.referenceTime ?? .distantFuture) < ($1.referenceTime ?? .distantFuture)
        }
    }

    /// Every departure on the board (today and tomorrow).
    static func departures(from fetcher: FlightFetcher) -> [RampDeparture] {
        var seen = Set<String>()
        var result: [RampDeparture] = []
        for flight in fetcher.departures + fetcher.tomorrowDepartures where !flight.isArrival {
            let vm = FlightRowViewModel(flight: flight)
            guard seen.insert(vm.trackID).inserted else { continue }
            // While the board is frozen, a new pushback time is only on the flight's page.
            let page = fetcher.boardStuckSince == nil ? nil : fetcher.flightPage(for: flight)?.departure
            let pageTime = page?.isRunwayTime == false ? page?.bestDeparture : nil
            result.append(RampDeparture(
                id: vm.trackID,
                label: "\(vm.shortAirline) \(flight.flightNumber)",
                destination: shortCity(flight.city),
                gate: fetcher.rampGate(for: flight),
                time: pageTime ?? vm.expectedDepartureDate(),
                isCancelled: vm.isCancelled,
                hasLeft: flight.remarks.uppercased().hasPrefix("DEPARTED")
            ))
        }
        return result.sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
    }

    /// The next departure out of `gate` after `date` (a few minutes of slack,
    /// since a turn can start a little after the departure was due).
    static func nextDeparture(
        fromGate gate: String,
        after date: Date,
        in departures: [RampDeparture]
    ) -> RampDeparture? {
        let key = TurnaroundShared.normalizedGate(gate)
        return departures.first { departure in
            guard !departure.isCancelled, !departure.hasLeft,
                  let departureGate = departure.gate,
                  TurnaroundShared.normalizedGate(departureGate) == key,
                  let time = departure.time else { return false }
            return time > date.addingTimeInterval(-15 * 60)
        }
    }

    /// Gates seen on today's board, in number order ("1", "2", "5", ...).
    static func knownGates(arrivals: [RampArrival], departures: [RampDeparture]) -> [String] {
        let all = arrivals.compactMap(\.gate) + departures.compactMap(\.gate)
        let unique = Set(all.map(TurnaroundShared.normalizedGate).filter { !$0.isEmpty && $0 != "-" })
        return unique.sorted { lhs, rhs in
            switch (Int(lhs), Int(rhs)) {
            case let (l?, r?): return l < r
            default: return lhs < rhs
            }
        }
    }

    /// Arrivals in your shift (and at your gates), plus any you're tracking.
    static func shiftArrivals(
        _ arrivals: [RampArrival],
        shift: RampShift,
        trackedIDs: Set<String>,
        now: Date = Date()
    ) -> [RampArrival] {
        let window = shift.window(around: now)
        return arrivals.filter { arrival in
            if shift.includeTracked, trackedIDs.contains(arrival.id) { return true }
            guard let time = arrival.referenceTime else { return false }
            return window.contains(time) && shift.coversGate(arrival.gate)
        }
    }

    // MARK: Matching what someone typed or said

    /// "AA4420", "aa 4420", "American 4420", "4420" -> "4420"
    static func digits(_ text: String) -> String {
        String(text.filter(\.isNumber)).trimmingLeadingZeros
    }

    static func shortCity(_ city: String) -> String {
        city.split(separator: ",").first.map(String.init) ?? city
    }
}

private extension String {
    var trimmingLeadingZeros: String {
        let trimmed = drop { $0 == "0" }
        return trimmed.isEmpty ? (isEmpty ? "" : "0") : String(trimmed)
    }
}
