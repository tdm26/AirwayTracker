//
//  FlightSearchView.swift
//  Airwaytracker
//
//  Find any flight in the world, not just BGR traffic:
//  - by flight number ("AA 5026", "DL1234")
//  - by tail number ("N560NN"), showing every leg that plane flew today
//  - by route ("BGR" → "PHL"), listing every flight between the two
//

import SwiftUI

enum FlightSearchKind: String, CaseIterable, Identifiable {
    case flightNumber = "Flight"
    case tail = "Tail"
    case route = "Route"

    var id: String { rawValue }
}

enum FlightSearchDay: Int, CaseIterable, Identifiable {
    case yesterday = -1
    case today = 0
    case tomorrow = 1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .yesterday: return "Yesterday"
        case .today: return "Today"
        case .tomorrow: return "Tomorrow"
        }
    }

    var date: Date {
        Calendar.current.date(byAdding: .day, value: rawValue, to: Date()) ?? Date()
    }
}

struct FlightSearchView: View {
    @AppStorage("search.kind") private var kindRaw = FlightSearchKind.flightNumber.rawValue
    @AppStorage("search.recent") private var recentRaw = ""

    @State private var flightText = ""
    @State private var tailText = ""
    @State private var fromText = "BGR"
    @State private var toText = ""
    @State private var day: FlightSearchDay = .today

    @State private var isSearching = false
    @State private var errorText: String?
    @State private var flightResult: FlightStatsFlight?
    @State private var routeResults: [FlightStatsListing] = []
    @State private var aircraftDay: AircraftDay?
    @State private var hasSearched = false

    @FocusState private var focused: Bool

    private var kind: FlightSearchKind {
        FlightSearchKind(rawValue: kindRaw) ?? .flightNumber
    }

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    searchCard

                    if isSearching {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Searching…")
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                    } else if let errorText {
                        InlineNotice(text: errorText)
                    } else {
                        results
                    }

                    if !hasSearched && !recentSearches.isEmpty {
                        recentCard
                    }
                }
                .padding(.horizontal, AppTheme.screenPadding)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Find a Flight")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    // MARK: Search card

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Search by", selection: Binding(get: { kind }, set: { newKind in
                kindRaw = newKind.rawValue
                clearResults()
            })) {
                ForEach(FlightSearchKind.allCases) { Text(localizing: $0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            // This card is always on the dark night-sky background. In Light Mode the
            // segmented control turned white and looked out of place, so keep it dark.
            .environment(\.colorScheme, .dark)

            switch kind {
            case .flightNumber:
                field("Flight number, e.g. AA 5026", text: $flightText, capitalization: .characters)
            case .tail:
                field("Tail number, e.g. N560NN", text: $tailText, capitalization: .characters)
                Text("Shows every flight this plane has flown in the last day.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            case .route:
                HStack(spacing: 10) {
                    field("From", text: $fromText, capitalization: .characters)
                    Button {
                        let from = fromText
                        fromText = toText
                        toText = from
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .foregroundStyle(AppTheme.accent)
                    }
                    .accessibilityLabel("Swap airports")
                    field("To", text: $toText, capitalization: .characters)
                }
                Text("Use 3-letter airport codes, like BGR and PHL.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            if kind != .tail {
                Picker("Day", selection: $day) {
                    ForEach(FlightSearchDay.allCases) { Text(localizing: $0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .environment(\.colorScheme, .dark)
            }

            Button {
                Task { await search() }
            } label: {
                Label("Search", systemImage: "magnifyingglass")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSearch || isSearching)
        }
        .glassCard()
    }

    private func field(_ prompt: String, text: Binding<String>, capitalization: TextInputAutocapitalization) -> some View {
        TextField("", text: text, prompt: Text(localizing: prompt).foregroundColor(AppTheme.tertiaryText))
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($focused)
            .onSubmit { Task { await search() } }
            .padding(12)
            .foregroundStyle(AppTheme.primaryText)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var canSearch: Bool {
        switch kind {
        case .flightNumber: return FlightNumberQuery(flightText) != nil
        case .tail: return tailText.filter { !$0.isWhitespace }.count >= 3
        case .route: return airportCode(fromText) != nil && airportCode(toText) != nil
        }
    }

    private func airportCode(_ text: String) -> String? {
        let code = text.uppercased().filter(\.isLetter)
        return (3...4).contains(code.count) ? code : nil
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if let flightResult {
            NavigationLink {
                FlightSearchDetailView(flight: flightResult)
            } label: {
                FlightSearchResultCard(flight: flightResult)
            }
            .buttonStyle(.plain)
        }

        if !routeResults.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader("\(routeResults.count) flights", systemImage: "list.bullet")
                ForEach(routeResults) { listing in
                    NavigationLink {
                        FlightSearchDetailView(
                            query: FlightNumberQuery(carrierCode: listing.carrierCode, number: listing.flightNumber),
                            date: day.date,
                            flightId: listing.flightId
                        )
                    } label: {
                        FlightListingRow(listing: listing, showsDestination: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if let aircraftDay {
            AircraftDayCard(day: aircraftDay)
        }

        if hasSearched && flightResult == nil && routeResults.isEmpty && aircraftDay == nil {
            InlineNotice(text: "Nothing found. Check the spelling and the day.", systemImage: "magnifyingglass", color: AppTheme.accent)
        }
    }

    // MARK: Recent

    private var recentSearches: [String] {
        recentRaw.split(separator: "|").map(String.init)
    }

    private func remember(_ entry: String) {
        var list = recentSearches.filter { $0 != entry }
        list.insert(entry, at: 0)
        recentRaw = list.prefix(8).joined(separator: "|")
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Recent", systemImage: "clock.arrow.circlepath") {
                Button("Clear") { recentRaw = "" }
                    .font(.caption)
            }
            ForEach(recentSearches, id: \.self) { entry in
                Button {
                    applyRecent(entry)
                } label: {
                    HStack {
                        Text(entry.replacingOccurrences(of: ":", with: " · "))
                            .foregroundStyle(AppTheme.primaryText)
                        Spacer()
                        Image(systemName: "arrow.up.left")
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .glassCard()
    }

    /// Entries look like "Flight:AA 5026", "Tail:N560NN", "Route:BGR-PHL".
    private func applyRecent(_ entry: String) {
        let parts = entry.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let recentKind = FlightSearchKind(rawValue: parts[0]) else { return }
        kindRaw = recentKind.rawValue
        switch recentKind {
        case .flightNumber: flightText = parts[1]
        case .tail: tailText = parts[1]
        case .route:
            let codes = parts[1].split(separator: "-").map(String.init)
            if codes.count == 2 { fromText = codes[0]; toText = codes[1] }
        }
        Task { await search() }
    }

    // MARK: Searching

    private func clearResults() {
        flightResult = nil
        routeResults = []
        aircraftDay = nil
        errorText = nil
        hasSearched = false
    }

    @MainActor
    private func search() async {
        guard canSearch, !isSearching else { return }
        focused = false
        clearResults()
        isSearching = true
        defer {
            isSearching = false
            hasSearched = true
        }

        do {
            switch kind {
            case .flightNumber:
                guard let query = FlightNumberQuery(flightText) else { return }
                remember("Flight:\(query.title)")
                flightResult = try await FlightStatsClient.flight(carrier: query.carrierCode, number: query.number, date: day.date)

            case .tail:
                let tail = tailText.uppercased().filter { !$0.isWhitespace }
                remember("Tail:\(tail)")
                aircraftDay = try await AircraftDayService.shared.day(for: tail)

            case .route:
                guard let from = airportCode(fromText), let to = airportCode(toText) else { return }
                remember("Route:\(from)-\(to)")
                let all = try await FlightStatsClient.route(from: from, to: to, date: day.date)
                // Codeshares repeat the same plane under other airlines' numbers.
                routeResults = all.filter { !$0.isCodeshare }
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Rows and cards

/// Compact summary of a flight: number, route, status.
struct FlightSearchResultCard: View {
    let flight: FlightStatsFlight

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(flight.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text(flight.carrierName)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                StatusPill(text: flight.statusLabel, color: flight.statusTint)
            }

            HStack(alignment: .top) {
                endpointColumn(flight.departure, time: flight.departure.estimatedActualText ?? flight.departure.scheduledText)
                Spacer()
                Image(systemName: "airplane")
                    .foregroundStyle(AppTheme.accent)
                    .padding(.top, 6)
                Spacer()
                endpointColumn(flight.arrival, time: flight.arrival.estimatedActualText ?? flight.arrival.scheduledText, trailing: true)
            }

            HStack {
                Text("Tap for details and where the plane is")
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryText)
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .glassCard()
    }

    private func endpointColumn(_ endpoint: FlightStatsEndpoint, time: String?, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(endpoint.code)
                .font(.title2.weight(.bold))
                .foregroundStyle(AppTheme.primaryText)
            Text(endpoint.city)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
            if let time {
                Text(time)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
            }
        }
    }
}

/// One row of a route or airport list.
struct FlightListingRow: View {
    let listing: FlightStatsListing
    var showsDestination = true

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(listing.title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                if let operatedBy = listing.operatedBy {
                    Text(operatedBy.replacingOccurrences(of: "Operated by ", with: ""))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                        .lineLimit(1)
                } else {
                    Text(listing.carrierName)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(listing.departureTimeText) → \(listing.arrivalTimeText)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                if showsDestination, let code = listing.otherAirportCode {
                    Text([code, listing.otherAirportCity].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .glassCard(padding: 12)
    }
}

/// A plane's day: every leg it flew, newest first.
struct AircraftDayCard: View {
    let day: AircraftDay

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.registration)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text([day.typeName, day.owner].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                }
                Spacer()
                if day.legs.last?.isAirborne == true {
                    StatusPill(text: "IN THE AIR", color: AppTheme.positive)
                } else if let lastSeen = day.lastSeen {
                    Text("Seen \(lastSeen.relativeAgeText())")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }

            if day.legs.isEmpty {
                Text("No flights in the last day.")
                    .foregroundStyle(AppTheme.secondaryText)
            } else {
                ForEach(day.legs.reversed()) { leg in
                    AircraftLegRow(leg: leg)
                }
            }
        }
        .glassCard()
    }
}

struct AircraftLegRow: View {
    let leg: AircraftLeg
    var highlight: String? = nil

    var body: some View {
        let content = HStack(spacing: 12) {
            Image(systemName: leg.isAirborne ? "airplane" : "airplane.arrival")
                .foregroundStyle(leg.isAirborne ? AppTheme.positive : AppTheme.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(leg.routeText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryText)
                    if let highlight {
                        StatusPill(text: highlight, color: AppTheme.warning)
                    }
                }
                Text(detailLine)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Spacer()
            if let flight = leg.flight, flight.arrivalDelayMinutes > 0 {
                StatusPill(text: "+\(flight.arrivalDelayMinutes)m", color: AppTheme.warning)
            }
            if leg.flight != nil || leg.flightQuery != nil {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .padding(.vertical, 4)

        if let flight = leg.flight {
            NavigationLink { FlightSearchDetailView(flight: flight) } label: { content }
                .buttonStyle(.plain)
        } else if let query = leg.flightQuery {
            NavigationLink { FlightSearchDetailView(query: query, date: leg.takeoff ?? Date()) } label: { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var detailLine: String {
        var parts: [String] = []
        if let flight = leg.flight {
            parts.append(flight.title)
        } else if let callsign = leg.callsign {
            parts.append(callsign)
        }
        if let takeoff = leg.takeoff {
            parts.append("Up \(takeoff.formatted(date: .omitted, time: .shortened))")
        }
        if leg.isAirborne {
            if let eta = leg.flight?.estimatedArrival {
                parts.append("Lands ~\(eta.formatted(date: .omitted, time: .shortened))")
            } else {
                parts.append("Flying now")
            }
        } else if let landing = leg.landing {
            parts.append("Down \(landing.formatted(date: .omitted, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Status styling

extension FlightStatsFlight {
    /// Short status for a pill: "ON TIME", "DELAYED 25m", "LANDED"…
    var statusLabel: String {
        if isCanceled { return "CANCELLED" }
        if isLanded { return "LANDED" }
        let delay = hasDeparted ? arrivalDelayMinutes : max(departureDelayMinutes, arrivalDelayMinutes)
        if delay >= 15 { return "DELAYED \(delay)m" }
        if hasDeparted { return "IN THE AIR" }
        return statusDescription.isEmpty ? status.uppercased() : statusDescription.uppercased()
    }

    var statusTint: Color {
        if isCanceled { return AppTheme.danger }
        switch statusColor.lowercased() {
        case "red": return AppTheme.danger
        case "yellow", "orange": return AppTheme.warning
        case "green": return AppTheme.positive
        default: return AppTheme.accent
        }
    }
}

#Preview {
    NavigationStack { FlightSearchView() }
}
