//
//  FlightPageLookup.swift
//  Airwaytracker
//
//  The Bangor board normally gives the ramp tools their gates and times. When
//  it stops updating, or leaves a gate blank, each flight's own FlightStats
//  page fills them in, so My Shift, Turnarounds, Siri and the widgets know what
//  the flight cards know without a card having to be on screen.
//

import Foundation

extension FlightFetcher {

    /// What the flight's own page said, if it has been looked up.
    func flightPage(for flight: Flight) -> BangorFlightDetails? {
        flightPages[Self.flightPageKey(for: flight)]
    }

    private static func flightPageKey(for flight: Flight) -> String {
        BangorFlightLookup.key(
            airline: FlightRowViewModel(flight: flight).flightStatsAirlineCode,
            number: flight.flightNumber,
            date: flight.date,
            isArrival: flight.isArrival
        )
    }

    /// Looks up the flights from an hour ago to eight hours ahead, one at a
    /// time. Call on the main thread; a second call while one runs does nothing,
    /// and each page is only downloaded again once it is 20 minutes old.
    func lookUpFlightPagesIfNeeded(now: Date = Date()) {
        guard !isLookingUpFlightPages else { return }

        let boardIsWorking = boardStuckSince == nil && lastFetchError == nil
        let window = now.addingTimeInterval(-3600)...now.addingTimeInterval(8 * 3600)
        let wanted = (arrivals + departures).filter { flight in
            let vm = FlightRowViewModel(flight: flight)
            guard let time = flight.isArrival ? vm.arrivalTargetDate() : vm.expectedDepartureDate(),
                  window.contains(time) else { return false }
            // Past its time but still on its way: the board gives no new time.
            let isLate = flight.isArrival && time < now && ["IN FLIGHT", "LEFT GATE"].contains(flight.remarks)
            return !boardIsWorking || isLate || Self.boardGate(of: flight, in: self) == nil
        }
        guard !wanted.isEmpty else { return }

        isLookingUpFlightPages = true
        Task { @MainActor [weak self] in
            var pages: [String: BangorFlightDetails] = [:]
            for flight in wanted {
                if let details = await BangorFlightLookup.details(
                    airline: FlightRowViewModel(flight: flight).flightStatsAirlineCode,
                    number: flight.flightNumber,
                    date: flight.date,
                    isArrival: flight.isArrival
                ) {
                    pages[Self.flightPageKey(for: flight)] = details
                }
            }
            guard let self else { return }
            self.isLookingUpFlightPages = false
            // Only today's pages are kept, and screens redraw only on a change.
            let merged = self.flightPages
                .filter { entry in wanted.contains { Self.flightPageKey(for: $0) == entry.key } }
                .merging(pages) { _, new in new }
            if merged != self.flightPages { self.flightPages = merged }
        }
    }

    /// The gate for a flight: the board's, else the one on the flight's page.
    func rampGate(for flight: Flight) -> String? {
        Self.boardGate(of: flight, in: self) ?? {
            let page = flightPage(for: flight)
            return flight.isArrival ? page?.arrivalGate : page?.departure?.gate
        }()
    }

    private static func boardGate(of flight: Flight, in fetcher: FlightFetcher) -> String? {
        if flight.isArrival { return fetcher.gateForArrival(flight) }
        let gate = flight.bagOrGate.trimmingCharacters(in: .whitespacesAndNewlines)
        return gate.isEmpty || gate == "-" ? nil : gate
    }
}
