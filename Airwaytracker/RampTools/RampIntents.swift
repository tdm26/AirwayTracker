//
//  RampIntents.swift
//  Airwaytracker
//
//  Siri and Shortcuts. Works with no setup: after the app is installed, say
//  things like:
//    "When does AA 4420 land in Airwaytracker?"
//    "Next arrival in Airwaytracker"
//    "What's on my shift in Airwaytracker?"
//    "Start a turnaround in Airwaytracker"   (Siri asks which gate)
//    "Off block in Airwaytracker"
//  They also show up in the Shortcuts app and in Spotlight.
//
//  App Intents are free: no Siri entitlement or paid service is needed.
//

import AppIntents
import Foundation

// MARK: - Loading the board for Siri

@MainActor
enum RampBoardLoader {
    private static var cached: FlightFetcher?

    /// A fetcher with a fresh board, or the last saved one if the network is slow.
    /// Re-used for 2 minutes so a few questions in a row don't refetch.
    static func load(timeout: TimeInterval = 10) async -> FlightFetcher {
        if let cached, let updated = cached.lastUpdated, Date().timeIntervalSince(updated) < 120 {
            return cached
        }

        let fetcher = cached ?? FlightFetcher.shared
        cached = fetcher
        let before = fetcher.lastUpdated
        // An error left over from an earlier try must not end the wait at once.
        let earlierError = fetcher.lastFetchError
        fetcher.fetchBGR()

        let deadline = Date().addingTimeInterval(timeout)
        while fetcher.lastUpdated == before,
              fetcher.lastFetchError == nil || fetcher.lastFetchError == earlierError,
              Date() < deadline {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return fetcher
    }
}

// MARK: - Flight entity ("AA 4420")

struct ArrivalFlightEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Arriving flight"
    static var defaultQuery = ArrivalFlightQuery()

    /// Airline code + number, no space: "AA4420".
    let id: String
    let origin: String?

    var label: String {
        let letters = id.prefix { !$0.isNumber }
        let numbers = id.drop { !$0.isNumber }
        return letters.isEmpty ? String(numbers) : "\(letters) \(numbers)"
    }

    var displayRepresentation: DisplayRepresentation {
        if let origin, !origin.isEmpty {
            return DisplayRepresentation(title: "\(label)", subtitle: "from \(origin)")
        }
        return DisplayRepresentation(title: "\(label)")
    }

    init(id: String, origin: String? = nil) {
        self.id = id.replacingOccurrences(of: " ", with: "").uppercased()
        self.origin = origin
    }

    init(arrival: RampArrival) {
        self.init(id: arrival.label, origin: arrival.origin)
    }
}

struct ArrivalFlightQuery: EntityStringQuery {

    func entities(for identifiers: [String]) async throws -> [ArrivalFlightEntity] {
        identifiers.map { ArrivalFlightEntity(id: $0) }
    }

    /// Anything with the flight number in it: "AA4420", "American 4420", "4420".
    func entities(matching string: String) async throws -> [ArrivalFlightEntity] {
        let wanted = RampBoard.digits(string)
        guard !wanted.isEmpty else { return [] }

        let fetcher = await RampBoardLoader.load()
        let arrivals = await MainActor.run { RampBoard.arrivals(from: fetcher) }
        let matches = uniqueByFlight(arrivals.filter { $0.flightNumber == wanted })
        if !matches.isEmpty { return matches }

        // Not on the board: still let Siri ask about it, the answer will say so.
        let letters = string.uppercased().filter { $0.isLetter }
        let airline = letters.hasPrefix("AMERICAN") || letters.isEmpty ? "AA" : String(letters.prefix(3))
        return [ArrivalFlightEntity(id: airline + wanted)]
    }

    /// Today's remaining arrivals, so Siri knows the flight numbers to listen for.
    func suggestedEntities() async throws -> [ArrivalFlightEntity] {
        let fetcher = await RampBoardLoader.load(timeout: 5)
        let now = Date()
        let arrivals = await MainActor.run { RampBoard.arrivals(from: fetcher, now: now) }
        return uniqueByFlight(arrivals.filter { arrival in
            guard let time = arrival.referenceTime else { return true }
            return time > now.addingTimeInterval(-60 * 60)
        })
    }

    private func uniqueByFlight(_ arrivals: [RampArrival]) -> [ArrivalFlightEntity] {
        var seen = Set<String>()
        return arrivals.compactMap { arrival in
            let entity = ArrivalFlightEntity(arrival: arrival)
            return seen.insert(entity.id).inserted ? entity : nil
        }
    }
}

// MARK: - Answers

enum RampSiriAnswers {

    /// The right day's copy of a flight: the one still to come, or the one that just got in.
    static func pick(_ candidates: [RampArrival], now: Date) -> RampArrival? {
        let recentOrUpcoming = candidates.filter { arrival in
            guard let time = arrival.gateTime ?? arrival.landingTime else { return false }
            return time > now.addingTimeInterval(-45 * 60)
        }
        return recentOrUpcoming.first ?? candidates.last
    }

    static func landing(_ arrival: RampArrival, now: Date) -> String {
        let stage = arrival.stage(at: now)
        let name = "\(arrival.label) from \(arrival.origin)"
        let gate = arrival.gateLabel.map { " It's going to \($0.lowercased())." } ?? " The gate isn't posted yet."
        let estimate = arrival.isLive ? "" : " That's the \(arrival.source.lowercased()) estimate."

        switch stage {
        case .cancelled:
            return "\(name) is cancelled."
        case .atGate:
            let when = (arrival.gateTime ?? arrival.landingTime).map { " It got in at \(RampFormat.time($0))." } ?? ""
            return "\(name) is at \(arrival.gateLabel?.lowercased() ?? "the gate").\(when)"
        case .landed, .taxiing:
            let landed = arrival.landingTime.map { " at \(RampFormat.time($0))" } ?? ""
            if let gateTime = arrival.gateTime, gateTime > now {
                return "\(name) landed\(landed) and should be at \(arrival.gateLabel?.lowercased() ?? "the gate") \(RampFormat.relative(gateTime, now: now)), at \(RampFormat.time(gateTime))."
            }
            return "\(name) landed\(landed) and is taxiing in.\(gate)"
        default:
            guard let landing = arrival.landingTime else {
                return "\(name) is on the board, but there's no landing time yet.\(gate)"
            }
            if landing <= now {
                return "\(name) was due to land at \(RampFormat.time(landing)). It should be on the ground now.\(gate)"
            }
            return "\(name) lands at \(RampFormat.time(landing)), \(RampFormat.relative(landing, now: now)).\(gate)\(estimate)"
        }
    }
}

// MARK: - "When does AA 4420 land?"

struct WhenDoesFlightLandIntent: AppIntent {
    static var title: LocalizedStringResource = "When Does a Flight Land?"
    static var description = IntentDescription("Tells you when a flight lands at Bangor and which gate it's going to.")

    @Parameter(title: "Flight", requestValueDialog: "Which flight? For example, AA 4420.")
    var flight: ArrivalFlightEntity

    static var parameterSummary: some ParameterSummary {
        Summary("When does \(\.$flight) land?")
    }

    init() {}

    init(flight: ArrivalFlightEntity) {
        self.flight = flight
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let fetcher = await RampBoardLoader.load()
        let now = Date()
        let wanted = RampBoard.digits(flight.id)
        let candidates = RampBoard.arrivals(from: fetcher, now: now).filter { $0.flightNumber == wanted }

        guard let arrival = RampSiriAnswers.pick(candidates, now: now) else {
            let offline = fetcher.lastUpdated == nil ? " I couldn't load the board, so check your connection." : ""
            return .result(dialog: "I can't find \(flight.label) on the Bangor arrivals for today or tomorrow.\(offline)")
        }
        return .result(dialog: "\(RampSiriAnswers.landing(arrival, now: now))")
    }
}

// MARK: - "Next arrival"

struct NextArrivalIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Arrival at Bangor"
    static var description = IntentDescription("Tells you the next flight landing at Bangor, when, and at which gate.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let fetcher = await RampBoardLoader.load()
        let now = Date()
        let next = RampBoard.arrivals(from: fetcher, now: now).first { arrival in
            let stage = arrival.stage(at: now)
            guard stage != .cancelled, stage != .atGate, let time = arrival.landingTime ?? arrival.gateTime else { return false }
            return time > now || stage == .landed || stage == .taxiing
        }
        guard let next else {
            return .result(dialog: "There are no more arrivals on the Bangor board right now.")
        }
        return .result(dialog: "\(RampSiriAnswers.landing(next, now: now))")
    }
}

// MARK: - "What's on my shift?"

struct MyShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Arrivals on My Shift"
    static var description = IntentDescription("How many arrivals are left on your shift, and the next one.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let shift = RampShiftShared.load() else {
            return .result(dialog: "You haven't set your shift yet. Open Airwaytracker, tap My Shift, and set your hours.")
        }
        let fetcher = await RampBoardLoader.load()
        let now = Date()
        let tracked = Set(TrackedFlightsStore.shared.myFlights.map(\.id))
        let mine = RampBoard.shiftArrivals(RampBoard.arrivals(from: fetcher, now: now), shift: shift, trackedIDs: tracked, now: now)
        let toGo = mine.filter { arrival in
            let stage = arrival.stage(at: now)
            return stage != .cancelled && stage != .atGate
        }

        guard let next = toGo.first else {
            let text = mine.isEmpty
                ? "No arrivals on your shift, \(shift.hoursText)."
                : "That's everything for your shift. All \(mine.count) arrivals are in."
            return .result(dialog: "\(text)")
        }
        let count = toGo.count == 1 ? "1 arrival left" : "\(toGo.count) arrivals left"
        return .result(dialog: "\(count) on your shift. Next: \(RampSiriAnswers.landing(next, now: now))")
    }
}

// MARK: - "How's the ramp?"

struct RampConditionsIntent: AppIntent {
    static var title: LocalizedStringResource = "Ramp Conditions"
    static var description = IntentDescription("Weather warnings, wind chill and what to watch out for on the Bangor ramp.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        async let status: Void = AirportDelayService.shared.refresh()
        async let forecast: Void = RampWeatherService.shared.refresh()
        _ = await (status, forecast)

        var parts = RampWeatherService.shared.alerts.prefix(2).map { "There's a \($0.event)." }
        guard let metar = AirportDelayService.shared.bangor?.metar, let temperature = metar.temperatureF else {
            parts.append("I couldn't load the airport weather right now.")
            return .result(dialog: "\(parts.joined(separator: " "))")
        }
        parts.append("It's \(Units.temperature(fahrenheit: temperature)) at Bangor.")
        let advisories = RampWeatherLogic.advisories(for: metar.rampInput)
        if advisories.isEmpty {
            parts.append("Nothing else to watch out for.")
        } else {
            parts += advisories.prefix(3).map { "\($0.title)." }
        }
        return .result(dialog: "\(parts.joined(separator: " "))")
    }
}

// MARK: - Turnarounds by voice

struct StartTurnaroundIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a Turnaround"
    static var description = IntentDescription("Marks an aircraft on block at a gate and starts its turnaround timer.")

    @Parameter(title: "Gate", requestValueDialog: "Which gate?")
    var gate: String

    static var parameterSummary: some ParameterSummary {
        Summary("On block at gate \(\.$gate)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let key = TurnaroundShared.normalizedGate(gate)
        guard !key.isEmpty else { throw $gate.needsValueError("Which gate?") }

        if let running = TurnaroundShared.activeTurn(atGate: key) {
            return .result(dialog: "A turn is already running at gate \(key). It started at \(RampFormat.time(running.onBlock)).")
        }

        let now = Date()
        let fetcher = await RampBoardLoader.load(timeout: 5)
        let arrivals = RampBoard.arrivals(from: fetcher, now: now)
        let arrival = arrivals.first { arrival in
            guard let arrivalGate = arrival.gate, TurnaroundShared.normalizedGate(arrivalGate) == key,
                  arrival.stage != .cancelled, let time = arrival.referenceTime else { return false }
            return time > now.addingTimeInterval(-30 * 60)
        }
        let departure = RampBoard.nextDeparture(fromGate: key, after: now, in: RampBoard.departures(from: fetcher))

        let record = TurnaroundShared.start(
            gate: key,
            arrivalFlight: arrival?.label,
            departureFlight: departure?.label,
            scheduledDeparture: departure?.time,
            at: now
        )
        TurnaroundStore.shared.reload()

        var text = "On block at gate \(key), \(RampFormat.time(record.onBlock)). Target \(record.targetMinutes) minutes."
        if let flight = record.departureFlight, let time = record.scheduledDeparture {
            text += " \(flight) departs at \(RampFormat.time(time))."
        }
        return .result(dialog: "\(text)")
    }
}

struct OffBlockIntent: AppIntent {
    static var title: LocalizedStringResource = "Off Block"
    static var description = IntentDescription("Ends a running turnaround and tells you how long it took.")

    @Parameter(title: "Gate")
    var gate: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Off block at gate \(\.$gate)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let active = TurnaroundShared.active()
        guard !active.isEmpty else {
            return .result(dialog: "No turnaround is running.")
        }

        let record: TurnaroundRecord
        if let gate, !TurnaroundShared.normalizedGate(gate).isEmpty {
            let key = TurnaroundShared.normalizedGate(gate)
            guard let match = active.first(where: { TurnaroundShared.normalizedGate($0.gate) == key }) else {
                let running = active.map(\.gate).joined(separator: ", ")
                return .result(dialog: "There's no turn running at gate \(key). Running now: gate \(running).")
            }
            record = match
        } else if active.count == 1 {
            record = active[0]
        } else {
            let running = active.map(\.gate).joined(separator: ", ")
            throw $gate.needsValueError("Turns are running at gates \(running). Which gate?")
        }

        guard let finished = TurnaroundShared.finish(id: record.id) else {
            return .result(dialog: "That turn had already ended.")
        }
        TurnaroundStore.shared.reload()

        var text = "Off block at gate \(finished.gate). The turn took \(RampFormat.duration(finished.elapsed()))"
        if let delta = finished.minutesVersusTarget {
            if delta > 0 { text += ", \(delta) over target." }
            else if delta < 0 { text += ", \(-delta) under target." }
            else { text += ", right on target." }
        } else {
            text += "."
        }
        return .result(dialog: "\(text)")
    }
}

// MARK: - Siri phrases

struct AirwayShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WhenDoesFlightLandIntent(),
            phrases: [
                "When does \(\.$flight) land in \(.applicationName)",
                "When does \(\.$flight) land with \(.applicationName)",
                "When does \(\.$flight) get in on \(.applicationName)",
                "When does a flight land in \(.applicationName)"
            ],
            shortTitle: "When Does It Land?",
            systemImageName: "airplane.arrival"
        )
        AppShortcut(
            intent: NextArrivalIntent(),
            phrases: [
                "Next arrival in \(.applicationName)",
                "What's the next arrival in \(.applicationName)",
                "What's landing next in \(.applicationName)"
            ],
            shortTitle: "Next Arrival",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: MyShiftIntent(),
            phrases: [
                "What's on my shift in \(.applicationName)",
                "My shift in \(.applicationName)",
                "How many arrivals are left in \(.applicationName)"
            ],
            shortTitle: "My Shift",
            systemImageName: "person.badge.clock"
        )
        AppShortcut(
            intent: RampConditionsIntent(),
            phrases: [
                "Ramp conditions in \(.applicationName)",
                "How's the ramp in \(.applicationName)"
            ],
            shortTitle: "Ramp Conditions",
            systemImageName: "thermometer.snowflake"
        )
        AppShortcut(
            intent: StartTurnaroundIntent(),
            phrases: [
                "Start a turnaround in \(.applicationName)",
                "On block in \(.applicationName)",
                "Start a turn in \(.applicationName)"
            ],
            shortTitle: "On Block",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: OffBlockIntent(),
            phrases: [
                "Off block in \(.applicationName)",
                "End the turnaround in \(.applicationName)",
                "Pushback in \(.applicationName)"
            ],
            shortTitle: "Off Block",
            systemImageName: "arrow.uturn.backward.circle"
        )
    }
}
