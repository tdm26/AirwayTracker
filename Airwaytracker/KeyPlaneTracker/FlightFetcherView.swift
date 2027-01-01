//
//  FlightFetcherView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/19/25.
//
//
import Foundation
import SwiftUI

// ------------------------------------------------------
// MARK: - FETCHER
// ------------------------------------------------------
extension FlightFetcher {

    // EXISTING — leave these alone
    var totalFlights: Int {
        arrivals.count + departures.count
    }

    var arrivalCount: Int {
        arrivals.count
    }

    var departureCount: Int {
        departures.count
    }

    var todayAAArrivals: [Flight] {
            arrivals.filter {
                Self.airportCalendar.isDateInToday($0.date) &&
                isAmerican($0.airline)
            }
        }

        // AA ONLY — TODAY — DEPARTURES
        var todayAADepartures: [Flight] {
            departures.filter {
                Self.airportCalendar.isDateInToday($0.date) &&
                isAmerican($0.airline)
            }
        }
}

private enum ScheduleMode: String, Codable {
    case arrivals
    case departures
}

private struct AirportDailyScheduleCache {
    let airportCode: String
    let mode: ScheduleMode
    let airportLocalDate: String
    var flightsByStableId: [String: Flight]
    var lastFullDayFetchAt: Date?
    var lastPartialRefreshAt: Date?
}

private struct CachedFlightRecord: Codable {
    let airline: String
    let flightNumber: String
    let city: String
    let time: String
    let remarks: String
    let bagOrGate: String
    let isArrival: Bool
    let date: Date
    let rolledOverToNextDay: Bool
    let aircraftType: String

    init(flight: Flight) {
        airline = flight.airline
        flightNumber = flight.flightNumber
        city = flight.city
        time = flight.time
        remarks = flight.remarks
        bagOrGate = flight.bagOrGate
        isArrival = flight.isArrival
        date = flight.date
        rolledOverToNextDay = flight.rolledOverToNextDay
        aircraftType = flight.aircraftType
    }

    var flight: Flight {
        Flight(
            airline: airline,
            flightNumber: flightNumber,
            city: city,
            time: time,
            remarks: remarks,
            bagOrGate: bagOrGate,
            isArrival: isArrival,
            date: date,
            rolledOverToNextDay: rolledOverToNextDay,
            aircraftType: aircraftType
        )
    }
}

private struct PersistedScheduleCache: Codable {
    let airportCode: String
    let mode: ScheduleMode
    let airportLocalDate: String
    let flightsByStableId: [String: CachedFlightRecord]
    let lastFullDayFetchAt: Date?
    let lastPartialRefreshAt: Date?

    init(cache: AirportDailyScheduleCache) {
        airportCode = cache.airportCode
        mode = cache.mode
        airportLocalDate = cache.airportLocalDate
        flightsByStableId = cache.flightsByStableId.mapValues(CachedFlightRecord.init)
        lastFullDayFetchAt = cache.lastFullDayFetchAt
        lastPartialRefreshAt = cache.lastPartialRefreshAt
    }

    var cache: AirportDailyScheduleCache {
        AirportDailyScheduleCache(
            airportCode: airportCode,
            mode: mode,
            airportLocalDate: airportLocalDate,
            flightsByStableId: flightsByStableId.mapValues { $0.flight },
            lastFullDayFetchAt: lastFullDayFetchAt,
            lastPartialRefreshAt: lastPartialRefreshAt
        )
    }
}


final class FlightFetcher: ObservableObject {

    /// One board for the whole app. Home, the flight list, favorites and the
    /// ramp screens each used to make their own, so every screen re-read the
    /// saved board and downloaded it again; now opening the list from Home
    /// shows the board Home already has.
    static let shared = FlightFetcher()

    @Published var arrivals: [Flight] = [] { didSet { noteRegionalPartners() } }
    @Published var departures: [Flight] = [] { didSet { noteRegionalPartners() } }
    @Published var lastUpdated: Date? = nil
    @Published private(set) var lastFetchError: String?
    /// When the airport last wrote its board, if that was too long ago to trust.
    @Published private(set) var boardStuckSince: Date?
    @Published private(set) var diagnostics: [String] = []
    /// Flights looked up on their own pages (see FlightPageLookup).
    @Published var flightPages: [String: BangorFlightDetails] = [:]
    var isLookingUpFlightPages = false

    private var lastSuccessfulSnapshot: (arrivals: [Flight], departures: [Flight])?
    /// When today's earlier arrivals were last filled in from FlightStats.
    private var lastEarlierArrivalsBackfill: Date?
    /// When today's early-morning departures were last filled in from FlightStats.
    fileprivate var lastEarlierDeparturesBackfill: Date?
    /// Tomorrow's American flights (board rows + FlightStats schedule), for the Tomorrow tab.
    @Published var tomorrowArrivals: [Flight] = []
    @Published var tomorrowDepartures: [Flight] = []
    @Published var isLoadingTomorrow = false
    fileprivate var lastTomorrowFetch: Date?
    /// Rows from the BGR board's "for Tomorrow" section, kept for the Tomorrow tab.
    fileprivate var boardTomorrowRows: [Flight] = []
    private var dailyScheduleCaches: [String: AirportDailyScheduleCache] = [:]
    private static let scheduleCacheDefaultsKey = "Airwaytracker.BGRDailyScheduleCache.v2"
    // v2: v1 caches could hold tomorrow's morning flights filed under today
    // so they are dropped once.
    private static let airportTimeZone = TimeZone(identifier: "America/New_York") ?? .current
    fileprivate static let airportCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = airportTimeZone
        return calendar
    }()

    /// Lets the map paint Republic and SkyWest planes for the right airline.
    private func noteRegionalPartners() {
        RegionalPartners.shared.update(board: (arrivals + departures).map {
            (AirlineCodes.short(for: $0.airline), $0.flightNumber)
        })
    }

    init() {
        restoreScheduleCaches()
        publishScheduleFromCache(for: Date())
        // Keep the "Next arrival" home screen widget in step with the board.
        NextArrivalsWidgetFeed.shared.attach(self)
    }


    // ======================================================
    // MARK: - REGION (DC / PA)
    // ======================================================

    private enum Region {
        case dc
        case pa
    }

    private func region(for flight: Flight) -> Region? {
        let c = flight.city.lowercased()

        if c.contains("washington") { return .dc }
        if c.contains("philadelphia") { return .pa }

        return nil
    }

    // ✅ Arrival gate overrides from FlightStats (keyed per flight/day)
    @Published private(set) var arrivalGateOverride: [String: String] = [:]

    private func flightStatsCarrierCode(for flight: Flight) -> String {
        let upper = flight.airline.uppercased()
        if upper.contains("AMERICAN") || upper.contains("PIEDMONT") || upper.contains("ENVOY") {
            return "AA"
        }
        return String(upper.prefix(2))
    }

    private func arrivalGateKey(for flight: Flight) -> String {
        "\(flightStatsCarrierCode(for: flight))\(flight.flightNumber)_\(Self.localDayFormatter.string(from: flight.date))"
    }

    func cacheArrivalGateFromFlightStats(for flight: Flight, gate: String?) {
        var g = gate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if g.isEmpty { return }
        if g == "-" || g == "—" { return }

        // If FlightStats ever returns "Gate 3" style strings, normalize to "3"
        let up = g.uppercased()
        if up.hasPrefix("GATE ") {
            g = String(g.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard !g.isEmpty else { return }
        arrivalGateOverride[arrivalGateKey(for: flight)] = g
    }
    // ======================================================
    // MARK: - PUBLIC FETCH
    // ======================================================

    /// A board download is under way (main thread only). Several screens ask
    /// for the board as they open; they share one download.
    private var boardRequestInFlight = false

    /// Downloads the board only if the last good copy is older than `maxAge`.
    /// Screens call this when they open, so going back and forth doesn't
    /// re-download a board that's seconds old.
    func fetchBGRIfStale(maxAge: TimeInterval = 30) {
        if let lastUpdated, Date().timeIntervalSince(lastUpdated) < maxAge {
            return
        }
        fetchBGR()
    }

    func fetchBGR() {
        publishScheduleFromCache(for: Date())

        guard !boardRequestInFlight else { return }

        log("fetching BGR board")
        boardRequestInFlight = true

        Task { [weak self] in
            async let arrivalPage = Self.boardRows(arrivals: true)
            async let departurePage = Self.boardRows(arrivals: false)
            let result: Result<(BoardPage, BoardPage), Error>
            do {
                result = .success(try await (arrivalPage, departurePage))
            } catch {
                result = .failure(error)
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.boardRequestInFlight = false
                switch result {
                case .success(let (arrivals, departures)):
                    self.show(arrivals: arrivals, departures: departures, now: Date())
                case .failure(let error):
                    self.handleFetchFailure("BGR board network error: \(error.localizedDescription)")
                }
            }
        }
    }

    private struct BoardPage {
        let rows: [BangorBoard.Row]
        let writtenAt: Date?
    }

    private static func boardRows(arrivals: Bool) async throws -> BoardPage {
        var request = URLRequest(url: BangorBoard.url(arrivals: arrivals))
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await URLSession.shared.data(for: request)
        let lastModified = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Last-Modified")
        let writtenAt = BangorBoard.writtenAt(lastModified: lastModified)
        guard let html = String(data: data, encoding: .utf8),
              let rows = BangorBoard.rows(in: html, writtenAt: writtenAt ?? Date()) else {
            throw URLError(.cannotParseResponse)
        }
        return BoardPage(rows: rows, writtenAt: writtenAt)
    }

    private func show(arrivals arrivalPage: BoardPage, departures departurePage: BoardPage, now: Date) {
        let arrivalRefresh = flights(from: arrivalPage.rows, isArrival: true, now: now)
        let departureRefresh = flights(from: departurePage.rows, isArrival: false, now: now)
        logScheduleFetch(mode: .arrivals, fetched: arrivalRefresh.count, now: now)
        logScheduleFetch(mode: .departures, fetched: departureRefresh.count, now: now)

        arrivals = mergeDailyScheduleCache(newFlights: arrivalRefresh, mode: .arrivals, now: now)
        departures = mergeDailyScheduleCache(newFlights: departureRefresh, mode: .departures, now: now)
        let writtenAt = [arrivalPage.writtenAt, departurePage.writtenAt].compactMap { $0 }.min()
        boardStuckSince = BangorBoard.isStale(writtenAt: writtenAt, now: now) ? writtenAt : nil
        lastFetchError = nil
        lastUpdated = now
        lastSuccessfulSnapshot = (arrivals, departures)
        log("loaded \(arrivals.count) arrivals and \(departures.count) departures")
        backfillEarlierArrivalsIfNeeded()
        backfillEarlierDeparturesIfNeeded()
        keepBoardTomorrowRows(arrivalRefresh + departureRefresh)
    }

    /// The board's American flights.
    private func flights(from rows: [BangorBoard.Row], isArrival: Bool, now: Date) -> [Flight] {
        rows.filter { $0.airlineCode == "AA" }.map { row in
            Flight(
                airline: "American",
                flightNumber: row.flightNumber,
                city: Self.boardCityName(code: row.airportCode, fallback: row.city),
                time: row.time,
                remarks: row.remarks,
                bagOrGate: row.bagOrGate,
                isArrival: isArrival,
                date: row.day,
                rolledOverToNextDay: row.day > now
            )
        }
    }

    // ======================================================
    // MARK: - ARRIVAL GATE LOGIC
    // ======================================================

    // ======================================================
    // MARK: - ARRIVAL GATE LOGIC (use matching departure gate)
    // ======================================================

    func gateForArrival(_ arrival: Flight) -> String? {
        // 0) Prefer FlightStats override (real arrival gate at BGR)
        if let cached = arrivalGateOverride[arrivalGateKey(for: arrival)],
           !cached.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return cached
        }

        let fn = arrival.flightNumber
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        // 1) If we can find the SAME flight number in departures (same-day), use that gate.
        // Tomorrow's arrival used to get today's gate, because the day wasn't checked.
        let dep = (departures + tomorrowDepartures).first(where: {
            $0.flightNumber.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == fn
                && Self.airportCalendar.isDate($0.date, inSameDayAs: arrival.date)
        })

        if let dep = dep {
            let g = dep.bagOrGate.trimmingCharacters(in: .whitespacesAndNewlines)
            return (g.isEmpty || g == "-") ? nil : g
        }

        // 2) Late-night arrival: try infer gate from next-morning departure
        if let inferred = inferredGateForNightArrival(arrival) {
            let g = inferred.trimmingCharacters(in: .whitespacesAndNewlines)
            return (g.isEmpty || g == "-") ? nil : g
        }

        // ❌ Do NOT use arrival.bagOrGate here (it’s bag belt on arrivals)
        return nil
    }



    
    // ======================================================
    // MARK: - NEXT MORNING GATE INFERENCE
    // ======================================================

    private func inferredGateForNightArrival(_ arrival: Flight) -> String? {

        let city = arrival.city.lowercased()
        let arrivalRegion: Region

        if city.contains("washington") {
            arrivalRegion = .dc
        } else if city.contains("philadelphia") {
            arrivalRegion = .pa
        } else {
            return nil
        }

        let cal = Self.airportCalendar

        // Only a plane that stays the night goes out the next morning.
        guard let arrives = parseTimeOfDay(arrival.time) else { return nil }
        let arrivalHour = cal.component(.hour, from: arrives)
        guard arrivalHour >= 18 || arrivalHour < 3 else { return nil }
        let morning = cal.date(byAdding: .day, value: arrivalHour < 3 ? 0 : 1, to: arrival.date) ?? arrival.date

        let morningDep = (departures + tomorrowDepartures).filter { dep in
            guard cal.isDate(dep.date, inSameDayAs: morning), let t = parseTimeOfDay(dep.time) else { return false }
            let hour = cal.component(.hour, from: t)
            return hour >= 3 && hour <= 10
        }

        guard morningDep.count > 0 else { return nil }

        let regionMatches = morningDep.filter { dep in
            let c = dep.city.lowercased()
            switch arrivalRegion {
                case .dc: return c.contains("washington")
                case .pa: return c.contains("philadelphia")
            }
        }

        guard regionMatches.count > 0 else { return nil }

        let sorted = regionMatches.sorted { a, b in
            guard let ta = parseTimeOfDay(a.time),
                  let tb = parseTimeOfDay(b.time) else { return false }
            return ta < tb
        }

        guard let match = sorted.first else { return nil }

        let gate = match.bagOrGate
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return gate.isEmpty ? nil : gate
    }


    // ======================================================
    // MARK: - TIME HELPERS
    // ======================================================

    /// Shared formatter: this runs inside sort comparators on every refresh, and
    /// building a new DateFormatter per call made sorting the board slow.
    private static let timeOfDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = airportTimeZone
        f.dateFormat = "h:mma"
        return f
    }()

    fileprivate static let localDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = airportTimeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func parseTimeOfDay(_ t: String) -> Date? {
        let cleaned = t.trimmingCharacters(in: .whitespaces).uppercased()
        return Self.timeOfDayFormatter.date(from: cleaned)
    }

    private func dateTime(for flight: Flight) -> Date? {
        guard let timeOnly = parseTimeOfDay(flight.time) else { return nil }

        let cal = Self.airportCalendar
        var comps = cal.dateComponents([.year, .month, .day], from: flight.date)
        let tc = cal.dateComponents([.hour, .minute, .second], from: timeOnly)
        comps.hour = tc.hour
        comps.minute = tc.minute
        comps.second = tc.second
        return cal.date(from: comps)
    }
}

private extension FlightFetcher {
    func restoreScheduleCaches() {
        guard let data = UserDefaults.standard.data(forKey: Self.scheduleCacheDefaultsKey),
              let persisted = try? JSONDecoder().decode([PersistedScheduleCache].self, from: data) else {
            return
        }

        // uniqueKeysWithValues traps on a duplicate key, which would crash at launch
        // if the stored cache ever contained one. Keep the last entry instead.
        dailyScheduleCaches = Dictionary(
            persisted.map {
                (cacheKey(airportCode: $0.airportCode, mode: $0.mode, airportLocalDate: $0.airportLocalDate), $0.cache)
            },
            uniquingKeysWith: { _, latest in latest }
        )
        pruneOldScheduleCaches()
    }

    /// Only today's board is ever shown, but every day's cache was kept in
    /// UserDefaults forever. Keep yesterday and today, drop the rest.
    func pruneOldScheduleCaches(now: Date = Date()) {
        guard let yesterday = Self.airportCalendar.date(byAdding: .day, value: -1, to: now) else { return }
        let keep: Set<String> = [airportLocalDateString(for: yesterday), airportLocalDateString(for: now)]
        dailyScheduleCaches = dailyScheduleCaches.filter { keep.contains($0.value.airportLocalDate) }
    }

    func persistScheduleCaches() {
        pruneOldScheduleCaches()
        let persisted = dailyScheduleCaches.values.map(PersistedScheduleCache.init)

        guard let data = try? JSONEncoder().encode(persisted) else {
            log("[Schedule BUG] Failed to encode daily schedule cache.")
            return
        }

        UserDefaults.standard.set(data, forKey: Self.scheduleCacheDefaultsKey)
    }

    func publishScheduleFromCache(for date: Date) {
        let cachedArrivals = cachedFlights(mode: .arrivals, date: date)
        let cachedDepartures = cachedFlights(mode: .departures, date: date)

        if !cachedArrivals.isEmpty {
            arrivals = cachedArrivals
        }

        if !cachedDepartures.isEmpty {
            departures = cachedDepartures
        }

        if !cachedArrivals.isEmpty || !cachedDepartures.isEmpty {
            lastSuccessfulSnapshot = (arrivals, departures)
        }
    }

    func cachedFlights(mode: ScheduleMode, date: Date) -> [Flight] {
        let key = cacheKey(mode: mode, date: date)
        guard let cache = dailyScheduleCaches[key] else {
            return []
        }

        return sortedDailyFlights(Array(cache.flightsByStableId.values))
    }

    func mergeDailyScheduleCache(
        newFlights: [Flight],
        mode: ScheduleMode,
        now: Date
    ) -> [Flight] {
        let airportLocalDate = airportLocalDateString(for: now)
        let key = cacheKey(mode: mode, airportLocalDate: airportLocalDate)
        var cache = dailyScheduleCaches[key] ?? AirportDailyScheduleCache(
            airportCode: "BGR",
            mode: mode,
            airportLocalDate: airportLocalDate,
            flightsByStableId: [:],
            lastFullDayFetchAt: nil,
            lastPartialRefreshAt: nil
        )

        let cacheBefore = cache.flightsByStableId.count
        let filteredFlights = flightsInsideAirportLocalDay(newFlights, date: now)

        for newFlight in filteredFlights {
            let stableId = stableFlightID(for: newFlight, mode: mode)

            if let oldFlight = cache.flightsByStableId[stableId] {
                cache.flightsByStableId[stableId] = mergeFlightData(old: oldFlight, new: newFlight)
            } else {
                cache.flightsByStableId[stableId] = newFlight
            }
        }

        cache.lastPartialRefreshAt = now
        if filteredFlights.count >= cacheBefore {
            cache.lastFullDayFetchAt = now
        }

        dailyScheduleCaches[key] = cache
        persistScheduleCaches()

        let cacheAfter = cache.flightsByStableId.count
        log("[ScheduleMerge] airport=BGR mode=\(mode.rawValue) cacheBefore=\(cacheBefore) partialFetched=\(filteredFlights.count) cacheAfter=\(cacheAfter) deleted=0")

        if cacheAfter < cacheBefore {
            log("[Schedule BUG] Partial refresh reduced daily schedule count. This should not happen.")
        }

        let merged = sortedDailyFlights(Array(cache.flightsByStableId.values))
        auditKnownAfternoonFlights(in: merged, mode: mode, now: now)
        return merged
    }

    func mergeFlightData(old: Flight, new: Flight) -> Flight {
        let remarks = remarkRank(new) >= remarkRank(old) ? new.remarks : old.remarks
        let bagOrGate = meaningful(new.bagOrGate) ? new.bagOrGate : old.bagOrGate
        let aircraftType = meaningful(new.aircraftType) ? new.aircraftType : old.aircraftType

        return Flight(
            airline: meaningful(new.airline) ? new.airline : old.airline,
            flightNumber: meaningful(new.flightNumber) ? new.flightNumber : old.flightNumber,
            city: meaningful(new.city) ? new.city : old.city,
            time: meaningful(new.time) ? new.time : old.time,
            remarks: remarks,
            bagOrGate: bagOrGate,
            isArrival: new.isArrival,
            date: new.date,
            rolledOverToNextDay: new.rolledOverToNextDay,
            aircraftType: aircraftType
        )
    }

    func flightsInsideAirportLocalDay(_ flights: [Flight], date: Date) -> [Flight] {
        let interval = airportLocalDayRange(date: date)

        return flights.filter { flight in
            guard let scheduledTime = dateTime(for: flight) else {
                return interval.contains(flight.date)
            }

            return interval.contains(scheduledTime)
        }
    }

    func airportLocalDayRange(date: Date) -> DateInterval {
        let start = Self.airportCalendar.startOfDay(for: date)
        let end = Self.airportCalendar.date(byAdding: .day, value: 1, to: start)!
        return DateInterval(start: start, end: end)
    }

    func airportLocalDateString(for date: Date) -> String {
        Self.localDayFormatter.string(from: date)
    }

    func cacheKey(
        airportCode: String = "BGR",
        mode: ScheduleMode,
        date: Date
    ) -> String {
        cacheKey(
            airportCode: airportCode,
            mode: mode,
            airportLocalDate: airportLocalDateString(for: date)
        )
    }

    func cacheKey(
        airportCode: String = "BGR",
        mode: ScheduleMode,
        airportLocalDate: String
    ) -> String {
        "\(airportCode)-\(mode.rawValue)-\(airportLocalDate)"
    }

    func stableFlightID(for flight: Flight, mode: ScheduleMode) -> String {
        let scheduledTime = dateTime(for: flight) ?? flight.date
        let localDate = airportLocalDateString(for: scheduledTime)
        let flightNumber = stableKeyPart("\(flightStatsCarrierCode(for: flight))\(flight.flightNumber)")
        let city = stableKeyPart(flight.city)

        return "BGR-\(mode.rawValue)-\(flightNumber)-\(localDate)-\(city)"
    }

    func stableKeyPart(_ value: String) -> String {
        value
            .uppercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: "-")
    }

    func sortedDailyFlights(_ flights: [Flight]) -> [Flight] {
        flights.sorted {
            (dateTime(for: $0) ?? $0.date) < (dateTime(for: $1) ?? $1.date)
        }
    }

    func meaningful(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "-" && trimmed != "—"
    }

    func remarkRank(_ flight: Flight) -> Int {
        let remarks = flight.remarks.uppercased()
        if remarks.contains("CANCEL") { return 5 }
        if remarks.contains("LANDED") || remarks.contains("ARRIVED") || remarks.contains("DEPARTED") { return 4 }
        if remarks.contains(":") { return 3 }
        if meaningful(flight.remarks) { return 2 }
        return 1
    }

    func logScheduleFetch(mode: ScheduleMode, fetched: Int, now: Date) {
        let localDate = airportLocalDateString(for: now)
        log("[ScheduleFetch] airport=BGR mode=\(mode.rawValue) date=\(localDate) rangeLocal=00:00-23:59 fetched=\(fetched) pages=1 source=fullDay")
    }

    func auditKnownAfternoonFlights(in flights: [Flight], mode: ScheduleMode, now: Date) {
        guard mode == .arrivals else { return }

        let expectedFlights = [
            (label: "AA6038", hour: 16, minute: 9),
            (label: "AA4348", hour: 16, minute: 33),
            (label: "AA5505", hour: 16, minute: 50)
        ]

        for expected in expectedFlights {
            let exactMatch = flights.first { flight in
                guard flightLabel(for: flight) == expected.label,
                      let scheduled = dateTime(for: flight) else {
                    return false
                }

                let components = Self.airportCalendar.dateComponents([.hour, .minute], from: scheduled)
                return components.hour == expected.hour && components.minute == expected.minute
            }

            let fallbackMatch = exactMatch ?? flights.first {
                flightLabel(for: $0) == expected.label
            }

            guard let flight = fallbackMatch,
                  let scheduled = dateTime(for: flight) else {
                log("[ScheduleAudit] expectedFlight=\(expected.label) scheduled=\(String(format: "%02d:%02d", expected.hour, expected.minute)) found=false section=missing")
                log("[Schedule BUG] Known afternoon flight missing from daily cache.")
                continue
            }

            let section = scheduled >= now ? "upcoming" : "earlierToday"
            let scheduledText = String(
                format: "%02d:%02d",
                Self.airportCalendar.component(.hour, from: scheduled),
                Self.airportCalendar.component(.minute, from: scheduled)
            )
            log("[ScheduleAudit] expectedFlight=\(expected.label) scheduled=\(scheduledText) found=true section=\(section)")
        }
    }

    func flightLabel(for flight: Flight) -> String {
        "\(flightStatsCarrierCode(for: flight))\(flight.flightNumber)"
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
    }

    func handleFetchFailure(_ message: String) {
        DispatchQueue.main.async {
            self.lastFetchError = message
            if let snapshot = self.lastSuccessfulSnapshot,
               self.arrivals.isEmpty,
               self.departures.isEmpty {
                self.arrivals = snapshot.arrivals
                self.departures = snapshot.departures
            } else if self.arrivals.isEmpty || self.departures.isEmpty {
                self.publishScheduleFromCache(for: Date())
            }
            self.log(message)
            self.backfillEarlierArrivalsIfNeeded()
            self.backfillEarlierDeparturesIfNeeded()
        }
    }

    private static let logTimestampFormatter = ISO8601DateFormatter()

    func log(_ message: String) {
        let entry = "[\(Self.logTimestampFormatter.string(from: Date()))] \(message)"
        diagnostics.insert(entry, at: 0)
        diagnostics = Array(diagnostics.prefix(40))
        print("✈️ [BGR Ops] \(message)")
    }
}

func isAmerican(_ airline: String) -> Bool {
    let a = airline.lowercased()
    return a.contains("american") ||
           a.contains("envoy") ||
           a.contains("piedmont")
}


// ------------------------------------------------------
// MARK: - EARLIER ARRIVALS (FlightStats airport board)
// ------------------------------------------------------
//
// The BGR board only lists flights that haven't arrived yet, so a morning
// arrival disappears from it once it lands. If the app wasn't open that
// morning, "Full Day" and "Earlier Today" never saw it. FlightStats' BGR
// arrivals page lists the whole day (in 6-hour pages), so today's American
// arrivals that already landed and aren't in the cache are filled in from it.
// When the board has stopped updating, the rest of the day is filled in too.

extension FlightFetcher {

    /// False when the board is unreachable or stopped updating, so a flight
    /// missing from it says nothing about whether it landed or left.
    private var boardIsWorking: Bool { boardStuckSince == nil && lastFetchError == nil }

    func backfillEarlierArrivalsIfNeeded(now: Date = Date()) {
        if let last = lastEarlierArrivalsBackfill, now.timeIntervalSince(last) < 20 * 60 { return }
        lastEarlierArrivalsBackfill = now

        Task { [weak self] in
            let found = (try? await FlightStatsClient.board(airport: "BGR", arrivals: true, date: now)) ?? []
            await MainActor.run { [weak self] in
                // Nothing came back: look again in 3 minutes, not 20.
                if found.isEmpty { self?.lastEarlierArrivalsBackfill = now.addingTimeInterval(-17 * 60) }
                self?.mergeEarlierArrivals(found, now: now)
            }
        }
    }

    private func mergeEarlierArrivals(_ found: [FlightStatsListing], now: Date) {
        let today = Self.airportCalendar.startOfDay(for: now)
        let known = Set(arrivals
            .filter { Self.airportCalendar.isDate($0.date, inSameDayAs: today) }
            .map { $0.flightNumber.trimmingCharacters(in: .whitespacesAndNewlines) })

        let missing: [Flight] = found
            .filter { listing in
                guard listing.carrierCode == "AA", !listing.isCodeshare,
                      let time = listing.sortTime,
                      Self.airportCalendar.isDate(time, inSameDayAs: today),
                      !known.contains(listing.flightNumber) else { return false }
                // A working board lists everything still to come.
                return time < now || !boardIsWorking
            }
            .map { listing in
                Flight(
                    airline: "American",
                    flightNumber: listing.flightNumber,
                    city: Self.boardCityName(code: listing.otherAirportCode ?? "", fallback: listing.otherAirportCity ?? listing.otherAirportCode ?? ""),
                    time: Self.boardTime(from: listing.arrivalTimeText),
                    // Already off a working board and past its arrival time: it landed.
                    remarks: boardIsWorking ? "LANDED" : "",
                    bagOrGate: "",
                    isArrival: true,
                    date: today
                )
            }

        guard !missing.isEmpty else {
            log("[EarlierArrivals] FlightStats listed \(found.count) arrivals, none missing")
            return
        }

        arrivals = mergeDailyScheduleCache(newFlights: missing, mode: .arrivals, now: now)
        log("[EarlierArrivals] added \(missing.count) earlier arrivals from FlightStats: \(missing.map(\.flightNumber).joined(separator: ", "))")
    }

    /// "10:14AM" → "10:14A", the board's style.
    fileprivate static func boardTime(from timeAMPM: String) -> String {
        let t = timeAMPM.uppercased().replacingOccurrences(of: " ", with: "")
        if t.hasSuffix("AM") || t.hasSuffix("PM") { return String(t.dropLast()) }
        return t
    }

    /// Use the board's city names so cards and gate/route lookups match.
    fileprivate static func boardCityName(code: String, fallback: String) -> String {
        switch code.uppercased() {
        case "PHL": return "Philadelphia, PA"
        case "DCA": return "Washington, DC (National)"
        case "CLT": return "Charlotte, NC"
        case "LGA": return "New York (LaGuardia)"
        case "JFK": return "New York (Kennedy)"
        case "ORD": return "Chicago, IL (O'Hare)"
        case "DFW": return "Dallas/Ft. Worth, TX"
        case "MIA": return "Miami, FL"
        case "BOS": return "Boston, MA"
        default: return fallback
        }
    }
}

// ------------------------------------------------------
// MARK: - Board lookup for the map
// ------------------------------------------------------
extension FlightFetcher {
    /// A BGR board row for one flight number: where it's going (departure)
    /// or coming from (arrival), as the board's city text.
    struct BoardRouteMatch: Hashable {
        let city: String
        let airline: String
        let isArrival: Bool
    }

    /// Today's and yesterday's BGR board rows (saved on the phone) whose
    /// flight number matches, e.g. "5898" for callsign PDT5898 / AA 5898.
    /// Lets the map find a plane's destination even when the online route
    /// database doesn't know the flight.
    static func boardMatches(flightNumber: String) -> [BoardRouteMatch] {
        let wanted = Self.flightDigits(flightNumber)
        guard !wanted.isEmpty,
              let data = UserDefaults.standard.data(forKey: Self.scheduleCacheDefaultsKey),
              let persisted = try? JSONDecoder().decode([PersistedScheduleCache].self, from: data) else {
            return []
        }

        var seen = Set<BoardRouteMatch>()
        var matches: [BoardRouteMatch] = []
        for cache in persisted {
            for record in cache.flightsByStableId.values where Self.flightDigits(record.flightNumber) == wanted {
                let match = BoardRouteMatch(city: record.city, airline: record.airline, isArrival: record.isArrival)
                if seen.insert(match).inserted {
                    matches.append(match)
                }
            }
        }
        return matches
    }

    /// "AA 05898" → "5898".
    private static func flightDigits(_ text: String) -> String {
        let digits = String(text.filter(\.isNumber))
        let trimmed = digits.drop { $0 == "0" }
        return String(trimmed)
    }
}

// ------------------------------------------------------
// MARK: - Full departures day (early-morning flights)
// ------------------------------------------------------
// The BGR board drops a departure soon after it leaves, so the 5–6 AM
// flights were gone by the time most people opened the app. FlightStats'
// departures pages list the whole day; any of today's American departures
// missing from the board are filled in from there.

extension FlightFetcher {

    func backfillEarlierDeparturesIfNeeded(now: Date = Date()) {
        if let last = lastEarlierDeparturesBackfill, now.timeIntervalSince(last) < 20 * 60 { return }
        lastEarlierDeparturesBackfill = now

        Task { [weak self] in
            let found = (try? await FlightStatsClient.board(airport: "BGR", arrivals: false, date: now)) ?? []
            await MainActor.run { [weak self] in
                // Nothing came back: look again in 3 minutes, not 20.
                if found.isEmpty { self?.lastEarlierDeparturesBackfill = now.addingTimeInterval(-17 * 60) }
                self?.mergeEarlierDepartures(found, now: now)
            }
        }
    }

    private func mergeEarlierDepartures(_ found: [FlightStatsListing], now: Date) {
        let today = Self.airportCalendar.startOfDay(for: now)
        let known = Set(departures
            .filter { Self.airportCalendar.isDate($0.date, inSameDayAs: today) }
            .map { $0.flightNumber.trimmingCharacters(in: .whitespacesAndNewlines) })

        let missing: [Flight] = found
            .filter { listing in
                guard listing.carrierCode == "AA", !listing.isCodeshare,
                      let time = listing.sortTime,
                      Self.airportCalendar.isDate(time, inSameDayAs: today) else { return false }
                return !known.contains(listing.flightNumber)
            }
            .map { listing in
                // Off the board and well past its time: it left. A flight only
                // just past its time keeps a blank remark, since it may be late.
                let leftAlready = boardIsWorking && (listing.sortTime ?? now) < now.addingTimeInterval(-30 * 60)
                return Flight(
                    airline: "American",
                    flightNumber: listing.flightNumber,
                    city: Self.boardCityName(code: listing.otherAirportCode ?? "", fallback: listing.otherAirportCity ?? listing.otherAirportCode ?? ""),
                    time: Self.boardTime(from: listing.departureTimeText),
                    remarks: leftAlready ? "DEPARTED" : "",
                    bagOrGate: "",
                    isArrival: false,
                    date: today
                )
            }

        guard !missing.isEmpty else {
            log("[EarlierDepartures] FlightStats listed \(found.count) departures, none missing")
            return
        }

        departures = mergeDailyScheduleCache(newFlights: missing, mode: .departures, now: now)
        log("[EarlierDepartures] added \(missing.count) departures from FlightStats: \(missing.map(\.flightNumber).joined(separator: ", "))")
    }
}

// ------------------------------------------------------
// MARK: - Tomorrow tab
// ------------------------------------------------------

extension FlightFetcher {

    private static var tomorrowDate: Date {
        airportCalendar.date(byAdding: .day, value: 1, to: airportCalendar.startOfDay(for: Date())) ?? Date()
    }

    fileprivate func keepBoardTomorrowRows(_ flights: [Flight]) {
        let tomorrow = Self.tomorrowDate
        boardTomorrowRows = flights.filter { Self.airportCalendar.isDate($0.date, inSameDayAs: tomorrow) }
        if !boardTomorrowRows.isEmpty {
            combineTomorrow(arrivals: tomorrowArrivals, departures: tomorrowDepartures)
        }
    }

    /// Tomorrow's American arrivals and departures. Refreshes at most every
    /// 30 minutes unless forced; schedules a day out barely change.
    func fetchTomorrow(force: Bool = false) {
        let now = Date()
        if !force, let last = lastTomorrowFetch, now.timeIntervalSince(last) < 30 * 60 { return }
        guard !isLoadingTomorrow else { return }
        lastTomorrowFetch = now
        isLoadingTomorrow = true
        let tomorrow = Self.tomorrowDate

        Task { [weak self] in
            async let arrivalList = FlightStatsClient.board(airport: "BGR", arrivals: true, date: tomorrow)
            async let departureList = FlightStatsClient.board(airport: "BGR", arrivals: false, date: tomorrow)
            let arrivals = ((try? await arrivalList) ?? []).compactMap { Self.tomorrowFlight($0, isArrival: true, day: tomorrow) }
            let departures = ((try? await departureList) ?? []).compactMap { Self.tomorrowFlight($0, isArrival: false, day: tomorrow) }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isLoadingTomorrow = false
                self.combineTomorrow(arrivals: arrivals, departures: departures)
                self.log("[Tomorrow] \(self.tomorrowArrivals.count) arrivals, \(self.tomorrowDepartures.count) departures")
            }
        }
    }

    /// FlightStats rows plus the board's own "for Tomorrow" rows (the board
    /// wins: it has gates and remarks), sorted by time.
    private func combineTomorrow(arrivals: [Flight], departures: [Flight]) {
        func merged(_ fromStats: [Flight], isArrival: Bool) -> [Flight] {
            let board = boardTomorrowRows.filter { $0.isArrival == isArrival }
            let boardNumbers = Set(board.map(\.flightNumber))
            let extra = fromStats.filter { !boardNumbers.contains($0.flightNumber) }
            return (board + extra).sorted { Self.minutesOfDay($0.time) < Self.minutesOfDay($1.time) }
        }
        tomorrowArrivals = merged(arrivals, isArrival: true)
        tomorrowDepartures = merged(departures, isArrival: false)
    }

    private static func tomorrowFlight(_ listing: FlightStatsListing, isArrival: Bool, day: Date) -> Flight? {
        guard listing.carrierCode == "AA", !listing.isCodeshare else { return nil }
        let code = listing.otherAirportCode ?? ""
        return Flight(
            airline: "American",
            flightNumber: listing.flightNumber,
            city: boardCityName(code: code, fallback: listing.otherAirportCity ?? code),
            time: boardTime(from: isArrival ? listing.arrivalTimeText : listing.departureTimeText),
            remarks: "SCHEDULED",
            bagOrGate: "",
            isArrival: isArrival,
            date: day
        )
    }

    /// "6:05A" → 365, for sorting.
    fileprivate static func minutesOfDay(_ boardTime: String) -> Int {
        let text = boardTime.uppercased().trimmingCharacters(in: .whitespaces)
        let isPM = text.hasSuffix("P") || text.hasSuffix("PM")
        let digits = text.filter { $0.isNumber || $0 == ":" }.split(separator: ":")
        guard digits.count == 2, var hour = Int(digits[0]), let minute = Int(digits[1]) else { return Int.max }
        if hour == 12 { hour = 0 }
        if isPM { hour += 12 }
        return hour * 60 + minute
    }
}
