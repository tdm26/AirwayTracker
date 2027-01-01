//
//  NextArrivalsWidgetFeed.swift
//  Airwaytracker
//
//  Keeps the "Next arrival" home screen widget up to date (app target only).
//
//  - Every time the arrivals board loads (or a gate comes in), it works out each
//    inbound flight's stage and times with RampArrivalPlanner, from the board alone.
//  - When a flight card has better times (live radar or FlightStats), the card
//    hands them over and they replace the board estimate for that flight.
//  - The next few arrivals are saved to the shared App Group, and the widget is
//    asked to redraw only when something it shows actually changed.
//

import Foundation
import Combine
import WidgetKit

/// Used from the main thread only (fetcher publishes and card updates arrive there).
final class NextArrivalsWidgetFeed {

    static let shared = NextArrivalsWidgetFeed()

    /// How many upcoming arrivals to hand the widget (the medium widget shows 3).
    private let maxItems = 5
    /// A card's live times are trusted for this long without a fresh update.
    private let liveLifetime: TimeInterval = 15 * 60

    private var boardItems: [NextArrivalItem] = []
    private var liveItems: [String: (item: NextArrivalItem, at: Date)] = [:]
    /// One per fetcher. The fetcher is held weakly so a closed screen's
    /// fetcher can be dropped (these used to pile up forever, and a new fetcher
    /// that reused a freed one's memory address was never followed).
    private final class Subscription {
        weak var fetcher: FlightFetcher?
        let cancellable: AnyCancellable
        init(fetcher: FlightFetcher, cancellable: AnyCancellable) {
            self.fetcher = fetcher
            self.cancellable = cancellable
        }
    }
    private var subscriptions: [ObjectIdentifier: Subscription] = [:]
    private var lastReloadKey: String?
    private var pendingWrite: DispatchWorkItem?

    private init() {}

    // MARK: Inputs

    /// Follow a fetcher's arrivals and gates. Safe to call for every FlightFetcher.
    func attach(_ fetcher: FlightFetcher) {
        subscriptions = subscriptions.filter { $0.value.fetcher != nil }
        let key = ObjectIdentifier(fetcher)
        if let existing = subscriptions[key], existing.fetcher === fetcher { return }

        let cancellable = fetcher.$arrivals
            .combineLatest(fetcher.$arrivalGateOverride, fetcher.$flightPages)
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self, weak fetcher] arrivals, _, _ in
                guard let self, let fetcher, !arrivals.isEmpty else { return }
                self.boardChanged(arrivals, fetcher: fetcher)
                fetcher.lookUpFlightPagesIfNeeded()
            }
        subscriptions[key] = Subscription(fetcher: fetcher, cancellable: cancellable)
    }

    /// A flight card worked out its stage. Only radar and FlightStats times
    /// are better than what the board gives us, so only those are kept.
    func cardUpdated(flight: Flight, trackID: String, origin: String, snapshot: RampArrivalSnapshot) {
        guard flight.isArrival,
              [.live, .lastRadar, .flightStats].contains(snapshot.source) else { return }

        let item = makeItem(flight: flight, trackID: trackID, origin: origin, snapshot: snapshot)
        if liveItems[trackID]?.item == item { return }
        liveItems[trackID] = (item, Date())
        scheduleWrite()
    }

    // MARK: Board

    private func boardChanged(_ arrivals: [Flight], fetcher: FlightFetcher) {
        let now = Date()
        var seen = Set<String>()
        var items: [NextArrivalItem] = []

        for flight in arrivals where flight.isArrival {
            let vm = FlightRowViewModel(flight: flight)
            let trackID = vm.trackID
            guard seen.insert(trackID).inserted else { continue }

            let boardTime = RampBoard.boardGateTime(for: flight, vm: vm)
            let snapshot = RampArrivalPlanner.plan(
                now: now,
                live: nil,
                flightStats: fetcher.flightPage(for: flight)?.arrival,
                boardTime: boardTime.date,
                boardTimeIsRevised: boardTime.isRevised,
                remarks: flight.remarks,
                gate: fetcher.rampGate(for: flight),
                isCancelled: vm.isCancelled,
                isAirborneBySchedule: vm.state(now: now) == .inFlight,
                windDirection: nil,
                windSpeedKnots: nil,
                rememberedRunway: nil
            )
            let origin = vm.originCode()
            items.append(makeItem(
                flight: flight,
                trackID: trackID,
                origin: origin == "—" ? shortCity(flight.city) : origin,
                snapshot: snapshot
            ))
        }

        boardItems = items
        scheduleWrite()
    }

    // MARK: Output

    private func scheduleWrite() {
        pendingWrite?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.write()
        }
        pendingWrite = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func write() {
        let now = Date()
        liveItems = liveItems.filter { now.timeIntervalSince($0.value.at) < liveLifetime }

        var byID: [String: NextArrivalItem] = [:]
        for item in boardItems { byID[item.id] = item }
        for (id, entry) in liveItems {
            // Keep the board's gate if the card didn't know one.
            var item = entry.item
            if item.gate == nil { item.gate = byID[id]?.gate }
            byID[id] = item
        }

        let upcoming = byID.values
            .filter { $0.isRelevant(at: now) }
            .sorted { lhs, rhs in
                (lhs.landingTime ?? lhs.gateTime ?? .distantFuture) < (rhs.landingTime ?? rhs.gateTime ?? .distantFuture)
            }
            .prefix(maxItems)

        let snapshot = NextArrivalsWidgetSnapshot(items: Array(upcoming), updatedAt: now)
        NextArrivalsWidgetShared.save(snapshot)

        // Redraw only when what the widget shows changed (stage, gate, or a time
        // moved by a minute or more), so we don't use up the widget's refresh budget.
        let reloadKey = snapshot.items.map { item in
            [
                item.id,
                item.stage.rawValue,
                item.gate ?? "-",
                item.landingTime.map { "\(Int($0.timeIntervalSince1970 / 60))" } ?? "-",
                item.gateTime.map { "\(Int($0.timeIntervalSince1970 / 60))" } ?? "-"
            ].joined(separator: "|")
        }.joined(separator: ";")

        if reloadKey != lastReloadKey {
            lastReloadKey = reloadKey
            WidgetCenter.shared.reloadTimelines(ofKind: NextArrivalsWidgetShared.widgetKind)
            // The Ramp widget falls back to your next shift arrival, so it needs the new times too.
            WidgetCenter.shared.reloadTimelines(ofKind: TurnaroundShared.widgetKind)
            // Let Siri know today's flight numbers ("When does AA 4420 land?").
            AirwayShortcuts.updateAppShortcutParameters()
        }
    }

    // MARK: Helpers

    private func makeItem(
        flight: Flight,
        trackID: String,
        origin: String,
        snapshot: RampArrivalSnapshot
    ) -> NextArrivalItem {
        let airline = FlightRowViewModel(flight: flight).shortAirline
        return NextArrivalItem(
            id: trackID,
            flightNumber: "\(airline) \(flight.flightNumber)",
            origin: origin,
            stage: snapshot.stage,
            landingTime: snapshot.landingTime,
            gateTime: snapshot.gateTime,
            gate: snapshot.gate,
            source: snapshot.source.rawValue,
            isLive: snapshot.source == .live
        )
    }

    /// "Philadelphia, PA" -> "Philadelphia"
    private func shortCity(_ city: String) -> String {
        city.split(separator: ",").first.map(String.init) ?? city
    }
}
