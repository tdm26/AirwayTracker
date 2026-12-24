//
//  RadarFeedGate.swift
//  Airwaytracker
//
//  Every request to a free radar feed goes through here, so the whole app
//  together (map, flight cards, Look Up) stays inside what each feed allows:
//
//    adsb.fi   1 request a second. Personal, non-commercial use only, with a
//              credit and link, so it's off when the paid tier is on.
//    adsb.lol  500 requests a day per internet connection without a key.
//              Open data (ODbL), commercial use allowed with credit.
//
//  Going over gets the phone blocked, which is why planes used to vanish.
//  Checked December 2026: github.com/adsbfi/opendata and
//  adsb.lol/docs/open-data/free-adsb-api.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // only for the tests on Linux
#endif

enum RadarFeed: String, CaseIterable, Sendable {
    case adsbFi = "adsb.fi"
    case adsbLol = "adsb.lol"

    /// Seconds to leave between two requests.
    var minimumGap: TimeInterval { 1.1 }

    /// A little under the feed's own daily limit; nil when it has none.
    var dailyLimit: Int? { self == .adsbLol ? 480 : nil }

    /// Background radar stops here so looking up one flight still works.
    var dailyRadarLimit: Int? { self == .adsbLol ? 400 : nil }

    /// Which feeds this build may use.
    static func allowed(isPaidApp: Bool) -> [RadarFeed] {
        isPaidApp ? [.adsbLol] : [.adsbFi, .adsbLol]
    }
}

enum RadarFeedError: LocalizedError, Equatable {
    /// We're holding back to respect the feed's limit; nothing was sent.
    case paused
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .paused: return "waiting for its limit"
        case .badStatus(let code): return "HTTP \(code)"
        }
    }
}

/// The bookkeeping for one feed. Plain values, so it can be tested.
struct RadarFeedBudget: Equatable {
    let feed: RadarFeed
    private(set) var day: Int = 0
    private(set) var usedToday = 0
    private(set) var nextSlot = Date.distantPast
    private(set) var blockedUntil = Date.distantPast

    /// More than this many seconds in the queue and the answer would be stale.
    static let longestWait: TimeInterval = 8

    init(feed: RadarFeed, day: Int = 0, usedToday: Int = 0) {
        self.feed = feed
        self.day = day
        self.usedToday = usedToday
    }

    /// adsb.lol counts in fixed 24-hour blocks from 1970, which is a UTC day.
    static func dayNumber(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970 / 86_400)
    }

    /// Reserves the next free moment, or nil when the feed must be left alone.
    mutating func reserve(isRadar: Bool, now: Date) -> Date? {
        let today = Self.dayNumber(now)
        if today != day {
            day = today
            usedToday = 0
        }
        guard now >= blockedUntil else { return nil }
        let limit = isRadar ? feed.dailyRadarLimit : feed.dailyLimit
        if let limit, usedToday >= limit { return nil }
        let slot = max(now, nextSlot)
        guard slot.timeIntervalSince(now) <= Self.longestWait else { return nil }
        nextSlot = slot.addingTimeInterval(feed.minimumGap)
        usedToday += 1
        return slot
    }

    /// Backs off after the feed says no.
    mutating func record(status: Int, retryAfter: TimeInterval?, now: Date) {
        let pause: TimeInterval
        switch status {
        case 429: pause = min(max(retryAfter ?? 60, 5), 86_400)
        case 401, 403: pause = 30 * 60
        case 500...: pause = 20
        default: return
        }
        blockedUntil = max(blockedUntil, now.addingTimeInterval(pause))
    }
}

actor RadarFeedGate {
    static let shared = RadarFeedGate()

    private var budgets: [RadarFeed: RadarFeedBudget] = [:]
    private let defaults = UserDefaults.standard

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Airwaytracker iOS app",
            "Accept": "application/json"
        ]
        return URLSession(configuration: configuration)
    }()

    func usedToday(_ feed: RadarFeed) -> Int {
        let budget = self.budget(for: feed)
        return budget.day == RadarFeedBudget.dayNumber(Date()) ? budget.usedToday : 0
    }

    /// Downloads `url` when the feed's limits allow it. `isRadar` marks the
    /// repeating map refresh, which gets a smaller share of the daily limit.
    func data(from url: URL, feed: RadarFeed, isRadar: Bool) async throws -> Data {
        var budget = self.budget(for: feed)
        let slot = budget.reserve(isRadar: isRadar, now: Date())
        save(budget)
        guard let slot else { throw RadarFeedError.paused }

        let wait = slot.timeIntervalSinceNow
        if wait > 0 {
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { return data }
        if !(200..<300).contains(http.statusCode) {
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            // Read it again: other requests may have finished while this one waited.
            var latest = self.budget(for: feed)
            latest.record(status: http.statusCode, retryAfter: retryAfter, now: Date())
            save(latest)
            throw RadarFeedError.badStatus(http.statusCode)
        }
        return data
    }

    // The count survives closing the app; the feed's limit does too.
    private func budget(for feed: RadarFeed) -> RadarFeedBudget {
        if let known = budgets[feed] { return known }
        return RadarFeedBudget(
            feed: feed,
            day: defaults.integer(forKey: "radarFeed.\(feed.rawValue).day"),
            usedToday: defaults.integer(forKey: "radarFeed.\(feed.rawValue).used")
        )
    }

    private func save(_ budget: RadarFeedBudget) {
        budgets[budget.feed] = budget
        guard budget.feed.dailyLimit != nil else { return }
        defaults.set(budget.day, forKey: "radarFeed.\(budget.feed.rawValue).day")
        defaults.set(budget.usedToday, forKey: "radarFeed.\(budget.feed.rawValue).used")
    }
}

/// How often the radar asks each feed.
enum RadarPacing {
    /// adsb.fi carries the picture, so adsb.lol only double-checks it once a
    /// minute. When adsb.lol is on its own it's asked often at first, then
    /// less, so its 500 a day lasts a whole shift.
    static func interval(
        for feed: RadarFeed,
        mainFeedWorking: Bool,
        usedToday: Int,
        refreshInterval: TimeInterval
    ) -> TimeInterval {
        guard feed == .adsbLol else { return refreshInterval }
        if mainFeedWorking { return 60 }
        switch usedToday {
        case ..<120: return max(10, refreshInterval)
        case ..<240: return 20
        default: return 60
        }
    }
}
