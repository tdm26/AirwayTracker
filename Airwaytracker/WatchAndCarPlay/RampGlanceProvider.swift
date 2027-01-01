//
//  RampGlanceProvider.swift
//  Airwaytracker
//
//  Keeps the Watch's ramp section in step with the turn timers, your shift and
//  the Bangor board.
//

import Foundation
import Combine

@MainActor
final class RampGlanceProvider: ObservableObject {
    static let shared = RampGlanceProvider()

    @Published private(set) var glance: RampGlance = .empty

    private var cancellables: Set<AnyCancellable> = []
    /// Enough to plan the next hour without a long list on a small screen.
    private let maxArrivals = 4

    private init() {
        let turnarounds = TurnaroundStore.shared
        Publishers.CombineLatest3(
            turnarounds.$records,
            turnarounds.$shift,
            FlightFetcher.shared.$lastUpdated
        )
        // Also lets the stores finish changing before they are read.
        .debounce(for: .seconds(1), scheduler: RunLoop.main)
        .sink { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        .store(in: &cancellables)
    }

    /// Reads the turns straight from where the widget and Siri save them too.
    func refresh(now: Date = Date()) {
        let turns = TurnaroundShared.active().map {
            RampGlance.Turn(id: $0.id, gateLabel: $0.gateLabel, onBlock: $0.onBlock, targetMinutes: $0.targetMinutes)
        }
        let next = RampGlance(turns: turns, arrivals: arrivals(now: now), generatedAt: now)
        if !next.hasSameContent(as: glance) || glance.generatedAt == .distantPast {
            glance = next
        }
    }

    private func arrivals(now: Date) -> [RampGlance.Arrival] {
        guard let shift = RampShiftShared.load() else { return [] }
        let fetcher = FlightFetcher.shared
        // Woken by the Watch before the board has loaded: keep the last list.
        guard !fetcher.arrivals.isEmpty else { return glance.arrivals }

        let board = RampBoard.arrivals(from: fetcher, now: now)
        let turns = RampBoard.plannedTurns(
            arrivals: board,
            departures: RampBoard.departures(from: fetcher),
            targetMinutes: TurnaroundShared.targetMinutes
        )
        let coming = RampBoard.shiftArrivals(
            board,
            shift: shift,
            trackedIDs: Set(TrackedFlightsStore.shared.myFlights.map(\.id)),
            now: now
        )
        .compactMap { arrival -> RampGlance.Arrival? in
            guard arrival.stage(at: now) != .cancelled,
                  let time = arrival.landingTime ?? arrival.gateTime, time > now else { return nil }
            return RampGlance.Arrival(
                id: arrival.id, label: arrival.label, origin: arrival.origin,
                gateLabel: arrival.gateLabel, time: time,
                departs: turns[arrival.id]?.departs,
                isTight: turns[arrival.id].map { $0.readyLate != nil }
            )
        }
        return Array(coming.prefix(maxArrivals))
    }
}
