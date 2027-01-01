//
//  FlightListView.swift
//  Airwaytrack
//
//  Created by CodeU on 11/25/25.
//

import Foundation
import SwiftUI

struct FlightListView: View {

    @ObservedObject private var fetcher = FlightFetcher.shared
    @AppStorage("tracker.selectedListMode") private var selectedListModeRaw = FlightListMode.arrivals.rawValue
    @AppStorage("tracker.selectedFlightListFilter") private var selectedFlightListFilterRaw = FlightListFilter.upcoming.rawValue
    @State private var expandedFlightID: String?
    @State private var showEarlierToday = false
    @State private var currentTime = Date()
    /// Flight picked for "Where's my plane?" (swipe or long-press a row).
    @State private var inboundLookup: InboundLookup?

    private let refreshTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    private static let completedFlightHistoryWindow: TimeInterval = 2 * 60 * 60
    private static let airportTimeZone = TimeZone(identifier: "America/New_York") ?? .current
    private static let airportCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = airportTimeZone
        return calendar
    }()

    // The list is rebuilt on every body evaluation (and every 60s), and these
    // used to be created per flight per call. Build them once.
    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = airportTimeZone
        formatter.dateFormat = format
        return formatter
    }
    private static let timeFormatter = makeFormatter("h:mma")
    private static let stableIDFormatter = makeFormatter("yyyy-MM-dd'T'HH:mm")
    private static let dayFormatter = makeFormatter("yyyy-MM-dd")
    private static let airportTimeRegex = try? NSRegularExpression(pattern: #"(\d{1,2}:\d{2})\s*([AP])M?"#)

    var body: some View {
        ZStack {
            AppBackground()

            let sections = currentFlightSections

            VStack(spacing: AppTheme.Spacing.s) {
                boardHeader
                    .padding(.horizontal, AppTheme.screenPadding)
                    .padding(.top, AppTheme.Spacing.s)

                OfflineBanner(message: "You're offline. Showing the last saved flight board.")

                if let lastFetchError = fetcher.lastFetchError, hasVisibleRows(in: sections) {
                    // Old flights are still on screen, so a small note is enough.
                    InlineNotice(text: lastFetchError)
                        .padding(.horizontal, AppTheme.screenPadding)
                }

                if let stuckSince = fetcher.boardStuckSince {
                    InlineNotice(text: boardStuckText(since: stuckSince))
                        .padding(.horizontal, AppTheme.screenPadding)
                }

                if selectedFilter == .tomorrow {
                    tomorrowList
                } else if sections.isEmpty && isInitialLoad {
                    LoadingStateView(message: "Loading American flights…")
                } else if !hasVisibleRows(in: sections) {
                    // Previously an empty board (or a failed first fetch) showed the
                    // loading spinner forever. Show a real empty state with a retry.
                    if fetcher.lastFetchError != nil {
                        ErrorStateView(
                            title: "Couldn't load the flight board",
                            message: "The BGR board didn't answer. Pull down or try again in a moment.",
                            isOffline: !NetworkMonitor.shared.isOnline,
                            retry: { fetcher.fetchBGR() }
                        )
                    } else {
                        EmptyStateView(
                            systemImage: selectedMode == .arrivals ? "airplane.arrival" : "airplane.departure",
                            title: emptyStateText,
                            message: emptyStateHelp,
                            actionTitle: "Refresh",
                            action: { fetcher.fetchBGR() }
                        )
                    }
                } else {
                    List {
                        visibleFlightSections(sections)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        fetcher.fetchBGR()
                        Haptics.success()
                    }
                }
            }
        }
        .onAppear {
            currentTime = Date()
            // Home usually loaded the board moments ago; it shows at once.
            fetcher.fetchBGRIfStale()
            if selectedFilter == .tomorrow { fetcher.fetchTomorrow() }
            print("[Preferences] restored selectedListMode=\(selectedMode.rawValue) selectedFlightListFilter=\(selectedFilter.rawValue)")
        }
        .onReceive(refreshTimer) { now in
            currentTime = now
            fetcher.fetchBGR()
        }
        // Keep the ramp "lands in 10 min" alerts in step with the board (no-op until a shift is set).
        .onReceive(fetcher.$arrivals) { _ in
            RampArrivalAlerts.reschedule(from: fetcher)
        }
        .onChange(of: selectedListModeRaw) { _, newValue in
            expandedFlightID = nil
            showEarlierToday = false
            print("[Preferences] saved selectedListMode=\(newValue)")
        }
        .onChange(of: selectedFlightListFilterRaw) { _, newValue in
            expandedFlightID = nil
            if selectedFilter == .earlierToday {
                showEarlierToday = true
            }
            if selectedFilter == .tomorrow {
                fetcher.fetchTomorrow()
            }
            print("[Preferences] saved selectedFlightListFilter=\(newValue)")
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(destination: FlightSearchView()) {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Find any flight")
            }
        }
        .sheet(item: $inboundLookup) { lookup in
            NavigationStack {
                FlightSearchDetailView(query: lookup.query, date: lookup.date)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { inboundLookup = nil }
                        }
                    }
            }
        }
    }

    // MARK: - Header

    /// Airport name, when the board was refreshed, and the two pickers, in one card.
    private var boardHeader: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BGR")
                        .font(AppTheme.Typography.title)
                        .foregroundStyle(AppTheme.primaryText)
                    Text("Bangor International Airport")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                if let updated = fetcher.lastUpdated {
                    HStack(spacing: 6) {
                        LiveDot(color: fetcher.lastFetchError == nil && fetcher.boardStuckSince == nil ? AppTheme.positive : AppTheme.warning)
                        Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            Picker("Arrivals or departures", selection: selectedModeBinding) {
                Text("Arrivals").tag(FlightListMode.arrivals)
                Text("Departures").tag(FlightListMode.departures)
            }
            .pickerStyle(.segmented)

            Picker("Show", selection: selectedFilterBinding) {
                ForEach(FlightListFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            }
            .pickerStyle(.segmented)
        }
        .glassCard(padding: 14)
        .sensoryFeedback(.selection, trigger: selectedListModeRaw)
        .sensoryFeedback(.selection, trigger: selectedFlightListFilterRaw)
    }

    private func boardStuckText(since date: Date) -> String {
        // Bangor time, like the rest of the board.
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
        style.timeZone = Self.airportTimeZone
        let when = date.formatted(style)
        return String(localized: "The airport's board hasn't updated since \(when). Today's flights are filled in from FlightStats.")
    }

    private var emptyStateHelp: String {
        switch selectedFilter {
        case .upcoming:
            return "Nothing else is due today. Check Full Day or Tomorrow to see more."
        case .fullDay, .earlierToday:
            return "The airport hasn't listed any American flights for today."
        case .tomorrow:
            return "Tomorrow's schedule usually shows up in the evening."
        }
    }

    // MARK: - Tomorrow

    private var tomorrowFlights: [Flight] {
        selectedMode == .arrivals ? fetcher.tomorrowArrivals : fetcher.tomorrowDepartures
    }

    @ViewBuilder
    private var tomorrowList: some View {
        if tomorrowFlights.isEmpty {
            if fetcher.isLoadingTomorrow {
                LoadingStateView(message: "Loading tomorrow's schedule…")
            } else {
                EmptyStateView(
                    systemImage: "calendar.badge.clock",
                    title: selectedMode == .arrivals ? "No arrivals listed for tomorrow yet" : "No departures listed for tomorrow yet",
                    message: emptyStateHelp,
                    actionTitle: "Try Again",
                    action: { fetcher.fetchTomorrow(force: true) }
                )
            }
        } else {
            List {
                Section(
                    header: ListSectionHeader(title: tomorrowHeader, systemImage: "calendar", count: tomorrowFlights.count)
                ) {
                    ForEach(tomorrowFlights) { flight in
                        TomorrowFlightRow(flight: flight)
                            .contentShape(Rectangle())
                            .onTapGesture { inboundLookup = InboundLookup(flight: flight) }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { fetcher.fetchTomorrow(force: true) }
        }
    }

    private var tomorrowHeader: String {
        let tomorrow = Self.airportCalendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let day = tomorrow.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return "\(selectedMode == .arrivals ? "Arrivals" : "Departures") · \(day)"
    }

    // MARK: - Helpers

    private var selectedMode: FlightListMode {
        FlightListMode(rawValue: selectedListModeRaw) ?? .arrivals
    }

    private var selectedFilter: FlightListFilter {
        FlightListFilter(rawValue: selectedFlightListFilterRaw) ?? .upcoming
    }

    private var selectedModeBinding: Binding<FlightListMode> {
        Binding {
            selectedMode
        } set: { newValue in
            selectedListModeRaw = newValue.rawValue
        }
    }

    private var selectedFilterBinding: Binding<FlightListFilter> {
        Binding {
            selectedFilter
        } set: { newValue in
            selectedFlightListFilterRaw = newValue.rawValue
        }
    }

    /// True until the first fetch finishes (successfully or not).
    private var isInitialLoad: Bool {
        fetcher.lastUpdated == nil && fetcher.lastFetchError == nil
    }

    private var currentFlights: [Flight] {
        selectedMode == .arrivals ? fetcher.arrivals : fetcher.departures
    }

    private var currentFlightSections: FlightListSections {
        buildFlightList(
            flights: currentFlights,
            mode: selectedMode,
            now: currentTime
        )
    }

    private var activeTitle: String {
        selectedMode == .arrivals ? "Active Arrivals" : "Active Departures"
    }

    private var nextTitle: String {
        selectedMode == .arrivals ? "Next Arrivals" : "Next Departures"
    }

    private var recentTitle: String {
        selectedMode == .arrivals ? "Recently Landed" : "Recently Departed"
    }

    private var emptyStateText: String {
        switch selectedFilter {
        case .upcoming:
            return selectedMode == .arrivals ? "No upcoming arrivals." : "No upcoming departures."
        case .fullDay:
            return "No flights for this airport day."
        case .earlierToday:
            return "No earlier flights for today."
        case .tomorrow:
            return "No flights found for tomorrow."
        }
    }

    @ViewBuilder
    private func visibleFlightSections(_ sections: FlightListSections) -> some View {
        switch selectedFilter {
        case .upcoming:
            if !sections.active.isEmpty {
                flightSection(activeTitle, models: sections.active)
            }

            if !sections.upcoming.isEmpty {
                flightSection(nextTitle, models: sections.upcoming)
            }

            if !sections.recentCompleted.isEmpty {
                flightSection(recentTitle, models: sections.recentCompleted)
            }

        case .fullDay:
            if !sections.active.isEmpty {
                flightSection(activeTitle, models: sections.active)
            }

            if !sections.upcoming.isEmpty {
                flightSection(nextTitle, models: sections.upcoming)
            }

            if !sections.recentCompleted.isEmpty {
                flightSection(recentTitle, models: sections.recentCompleted)
            }

            // Full Day means every flight of the day, so earlier ones are
            // listed open instead of folded away behind a count.
            if !sections.earlierToday.isEmpty {
                visibleEarlierTodaySection(models: sections.earlierToday)
            }

        case .earlierToday:
            if !sections.recentCompleted.isEmpty {
                flightSection(recentTitle, models: sections.recentCompleted)
            }

            if !sections.earlierToday.isEmpty {
                visibleEarlierTodaySection(models: sections.earlierToday)
            }

        case .tomorrow:
            EmptyView()
        }
    }

    private func hasVisibleRows(in sections: FlightListSections) -> Bool {
        switch selectedFilter {
        case .upcoming:
            return !sections.active.isEmpty || !sections.upcoming.isEmpty || !sections.recentCompleted.isEmpty
        case .fullDay:
            return !sections.isEmpty
        case .earlierToday:
            return !sections.recentCompleted.isEmpty || !sections.earlierToday.isEmpty
        case .tomorrow:
            return !tomorrowFlights.isEmpty
        }
    }

    @ViewBuilder
    private func flightSection(_ title: String, models: [FlightDisplayModel]) -> some View {
        Section(
            header: ListSectionHeader(title: title, systemImage: sectionIcon(for: title), count: models.count)
        ) {
            ForEach(models) { model in
                flightRow(model)
            }
        }
    }

    @ViewBuilder
    private func visibleEarlierTodaySection(models: [FlightDisplayModel]) -> some View {
        Section(
            header: ListSectionHeader(title: "Earlier Today", systemImage: "clock.arrow.circlepath", count: models.count)
        ) {
            ForEach(models) { model in
                flightRow(model)
            }
        }
    }

    private func sectionIcon(for title: String) -> String {
        if title == activeTitle { return "dot.radiowaves.left.and.right" }
        if title == nextTitle { return "clock" }
        return selectedMode == .arrivals ? "airplane.arrival" : "airplane.departure"
    }

    private func flightRow(_ model: FlightDisplayModel) -> some View {
        FlightRow(
            flight: model.flight,
            fetcher: fetcher,
            isExpanded: expandedFlightID == model.id,
            onToggleExpanded: {
                withAnimation {
                    expandedFlightID = expandedFlightID == model.id ? nil : model.id
                }
            }
        )
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        // "Where's my plane?": the earlier flights this plane is flying today.
        .swipeActions(edge: .leading) {
            Button {
                inboundLookup = InboundLookup(flight: model.flight)
            } label: {
                Label("Where's my plane?", systemImage: "airplane.arrival")
            }
            .tint(AppTheme.accent)
        }
        .contextMenu {
            Button {
                inboundLookup = InboundLookup(flight: model.flight)
            } label: {
                Label("Where's my plane?", systemImage: "airplane.arrival")
            }
        }
    }

    private func buildFlightList(
        flights: [Flight],
        mode: FlightListMode,
        now: Date
    ) -> FlightListSections {
        let displayModels = dedupedDisplayModels(
            flights.compactMap {
                makeFlightDisplayModel(
                    flight: $0,
                    mode: mode,
                    now: now
                )
            }
        )

        let active = displayModels
            .filter { model in
                model.shouldShowInMainList &&
                [.trackingActive, .airborneInbound, .arrivingSoon].contains(model.status)
            }
            .sorted { lhs, rhs in
                if lhs.status != rhs.status {
                    return lhs.status.priority < rhs.status.priority
                }
                return lhs.sortTime < rhs.sortTime
            }

        let upcoming = displayModels
            .filter { model in
                model.shouldShowInMainList &&
                [.scheduledFuture, .boardingOrPreDeparture, .cancelled].contains(model.status) &&
                model.sortTime >= now.addingTimeInterval(-15 * 60)
            }
            .sorted { $0.sortTime < $1.sortTime }

        let recentCompleted = displayModels
            .filter { model in
                model.shouldShowInMainList &&
                (
                    [.landedRecent, .departedRecent, .pastScheduledUnknown].contains(model.status) ||
                    (model.status == .cancelled && model.sortTime < now.addingTimeInterval(-15 * 60))
                )
            }
            .sorted { $0.sortTime > $1.sortTime }

        let earlierToday = displayModels
            .filter { $0.status == .completedOld }
            .sorted { $0.sortTime > $1.sortTime }

        return FlightListSections(
            active: active,
            upcoming: upcoming,
            recentCompleted: recentCompleted,
            earlierToday: earlierToday
        )
    }

    private func makeFlightDisplayModel(
        flight: Flight,
        mode: FlightListMode,
        now: Date
    ) -> FlightDisplayModel? {
        guard let scheduledTime = dateWithAirportTime(flight.time, on: flight.date) else {
            return nil
        }

        let dayStart = Self.airportCalendar.startOfDay(for: now)
        guard let dayEnd = Self.airportCalendar.date(byAdding: .day, value: 1, to: dayStart),
              scheduledTime >= dayStart,
              scheduledTime < dayEnd else {
            return nil
        }

        let actualOrEstimatedTime = actualOrEstimatedDate(for: flight, scheduledTime: scheduledTime)
        let sortTime = actualOrEstimatedTime ?? scheduledTime
        let isTracking = FlightLiveActivityManager.isTracking(id: trackingID(for: flight))
        let status = displayStatus(
            for: flight,
            scheduledTime: scheduledTime,
            sortTime: sortTime,
            now: now,
            isTracking: isTracking
        )
        var displayFlight = flight

        if status == .pastScheduledUnknown {
            displayFlight.remarks = "Past scheduled time"
        }

        return FlightDisplayModel(
            id: stableID(for: flight, mode: mode, scheduledTime: scheduledTime),
            flight: displayFlight,
            status: status,
            scheduledTime: scheduledTime,
            sortTime: sortTime,
            shouldShowInMainList: status != .completedOld
        )
    }

    private func displayStatus(
        for flight: Flight,
        scheduledTime: Date,
        sortTime: Date,
        now: Date,
        isTracking: Bool
    ) -> FlightDisplayStatus {
        let remarks = flight.remarks.uppercased()
        let recentlyCompletedCutoff = now.addingTimeInterval(-Self.completedFlightHistoryWindow)

        if remarks.contains("CANCEL") {
            return sortTime >= recentlyCompletedCutoff ? .cancelled : .completedOld
        }

        if isTracking {
            return .trackingActive
        }

        let isTerminal = flight.isArrival
            ? (remarks.contains("LANDED") || remarks.contains("ARRIVED"))
            : (remarks.contains("DEPARTED") || remarks.contains("AIRBORNE") || remarks.contains("WHEELS UP"))

        if isTerminal {
            if sortTime >= recentlyCompletedCutoff {
                return flight.isArrival ? .landedRecent : .departedRecent
            }
            return .completedOld
        }

        if sortTime >= now.addingTimeInterval(-15 * 60) {
            if flight.isArrival && sortTime <= now.addingTimeInterval(30 * 60) {
                return .arrivingSoon
            }

            if !flight.isArrival && sortTime <= now.addingTimeInterval(45 * 60) {
                return .boardingOrPreDeparture
            }

            return .scheduledFuture
        }

        if scheduledTime >= recentlyCompletedCutoff {
            return .pastScheduledUnknown
        }

        return .completedOld
    }

    private func dedupedDisplayModels(_ models: [FlightDisplayModel]) -> [FlightDisplayModel] {
        var bestByID: [String: FlightDisplayModel] = [:]

        for model in models {
            if let existing = bestByID[model.id] {
                if remarkRank(model.flight) > remarkRank(existing.flight) {
                    bestByID[model.id] = model
                }
            } else {
                bestByID[model.id] = model
            }
        }

        return Array(bestByID.values)
    }

    private func remarkRank(_ flight: Flight) -> Int {
        let remarks = flight.remarks.uppercased()

        if remarks.contains("CANCEL") { return 5 }
        if remarks.contains("LANDED") || remarks.contains("ARRIVED") || remarks.contains("DEPARTED") { return 4 }
        if normalizedAirportTimeString(from: flight.remarks) != nil { return 3 }
        if !remarks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return 2 }
        return 1
    }

    private func actualOrEstimatedDate(for flight: Flight, scheduledTime: Date) -> Date? {
        guard var parsed = dateWithAirportTime(flight.remarks, on: scheduledTime) else {
            return nil
        }

        if parsed.timeIntervalSince(scheduledTime) > 12 * 60 * 60 {
            parsed = parsed.addingTimeInterval(-24 * 60 * 60)
        } else if scheduledTime.timeIntervalSince(parsed) > 12 * 60 * 60 {
            parsed = parsed.addingTimeInterval(24 * 60 * 60)
        }

        return parsed
    }

    private func dateWithAirportTime(_ rawValue: String, on baseDate: Date) -> Date? {
        guard let timeString = normalizedAirportTimeString(from: rawValue) else {
            return nil
        }

        guard let timeOnly = Self.timeFormatter.date(from: timeString) else {
            return nil
        }

        var components = Self.airportCalendar.dateComponents([.year, .month, .day], from: baseDate)
        let timeComponents = Self.airportCalendar.dateComponents([.hour, .minute], from: timeOnly)
        components.hour = timeComponents.hour
        components.minute = timeComponents.minute
        components.second = 0

        return Self.airportCalendar.date(from: components)
    }

    private func normalizedAirportTimeString(from rawValue: String) -> String? {
        let upper = rawValue.uppercased()
        guard let regex = Self.airportTimeRegex else {
            return nil
        }

        let range = NSRange(upper.startIndex..., in: upper)
        guard let match = regex.firstMatch(in: upper, range: range),
              let clockRange = Range(match.range(at: 1), in: upper),
              let meridiemRange = Range(match.range(at: 2), in: upper) else {
            return nil
        }

        return "\(upper[clockRange])\(upper[meridiemRange])M"
    }

    private func stableID(for flight: Flight, mode: FlightListMode, scheduledTime: Date) -> String {
        let formatter = Self.stableIDFormatter

        let city = stableKeyPart(flight.city)
        let flightNumber = stableKeyPart("\(shortAirlineCode(for: flight))\(flight.flightNumber)")

        return "BGR-\(mode.rawValue)-\(flightNumber)-\(formatter.string(from: scheduledTime))-\(city)"
    }

    private func trackingID(for flight: Flight) -> String {
        let formatter = Self.dayFormatter

        return "\(shortAirlineCode(for: flight))\(flight.flightNumber)_\(formatter.string(from: flight.date))"
    }

    private func shortAirlineCode(for flight: Flight) -> String {
        let upper = flight.airline.uppercased()
        if upper.contains("AMERICAN") { return "AA" }
        if upper.contains("PIEDMONT") { return "PDT" }
        if upper.contains("ENVOY") { return "ENY" }
        if upper.contains("DELTA") { return "DL" }
        if upper.contains("UNITED") { return "UA" }
        if upper.contains("BREEZE") { return "MX" }
        return String(upper.prefix(2))
    }

    private func stableKeyPart(_ value: String) -> String {
        value
            .uppercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: "-")
    }
}

private enum FlightListMode: String {
    case arrivals
    case departures
}

private enum FlightListFilter: String, CaseIterable, Identifiable {
    case upcoming = "Upcoming"
    case fullDay = "Full Day"
    case earlierToday = "Earlier Today"
    case tomorrow = "Tomorrow"

    var id: String { rawValue }

    /// Shorter names so four segments fit on a phone.
    var label: String {
        switch self {
        case .upcoming: return "Upcoming"
        case .fullDay: return "Full Day"
        case .earlierToday: return "Earlier"
        case .tomorrow: return "Tomorrow"
        }
    }
}

/// A BGR board flight to open in the flight detail screen.
private struct InboundLookup: Identifiable {
    let query: FlightNumberQuery
    let date: Date

    var id: String { "\(query.title)-\(date.timeIntervalSince1970)" }

    init(flight: Flight) {
        // American, Piedmont and Envoy all fly under American's (AA) numbers.
        let airline = flight.airline.uppercased()
        let code: String
        if airline.contains("AMERICAN") || airline.contains("PIEDMONT") || airline.contains("ENVOY") {
            code = "AA"
        } else if airline.contains("DELTA") || airline.contains("ENDEAVOR") {
            code = "DL"
        } else if airline.contains("UNITED") {
            code = "UA"
        } else if airline.contains("BREEZE") {
            code = "MX"
        } else if airline.contains("ALLEGIANT") {
            code = "G4"
        } else {
            code = String(airline.prefix(2))
        }
        let digits = String(flight.flightNumber.filter(\.isNumber).drop { $0 == "0" })
        self.query = FlightNumberQuery(carrierCode: code, number: digits.isEmpty ? flight.flightNumber : digits)
        self.date = flight.date
    }
}

/// Simple row for tomorrow's schedule: no live tracking a day out.
private struct TomorrowFlightRow: View {
    let flight: Flight

    var body: some View {
        HStack(spacing: 12) {
            Text(flight.time)
                .font(AppTheme.Typography.time)
                .foregroundStyle(AppTheme.primaryText)
                // minWidth (not a fixed width) so larger text sizes don't cut the time off.
                .frame(minWidth: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    AirlineBadge(flight.airline)
                    Text(flight.flightNumber)
                        .font(AppTheme.Typography.flightNumber)
                        .foregroundStyle(AppTheme.primaryText)
                }
                Text(flight.isArrival ? "From \(flight.city)" : "To \(flight.city)")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            if !flight.bagOrGate.trimmingCharacters(in: .whitespaces).isEmpty {
                InfoChip(text: flight.isArrival ? "Bag \(flight.bagOrGate)" : "Gate \(flight.bagOrGate)")
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.tertiaryText)
                .accessibilityHidden(true)
        }
        .glassCard(padding: 12)
        // VoiceOver reads the row as one line: "10:42, AA 4420, From Philadelphia, Gate 3".
        .accessibilityElement(children: .combine)
    }
}

private enum FlightDisplayStatus: Equatable {
    case trackingActive
    case airborneInbound
    case arrivingSoon
    case boardingOrPreDeparture
    case scheduledFuture
    case landedRecent
    case departedRecent
    case pastScheduledUnknown
    case completedOld
    case cancelled

    var priority: Int {
        switch self {
        case .trackingActive:
            return 0
        case .airborneInbound, .arrivingSoon, .boardingOrPreDeparture:
            return 1
        case .scheduledFuture:
            return 2
        case .landedRecent, .departedRecent, .pastScheduledUnknown:
            return 3
        case .cancelled:
            return 4
        case .completedOld:
            return 5
        }
    }
}

private struct FlightDisplayModel: Identifiable {
    let id: String
    let flight: Flight
    let status: FlightDisplayStatus
    let scheduledTime: Date
    let sortTime: Date
    let shouldShowInMainList: Bool
}

private struct FlightListSections {
    let active: [FlightDisplayModel]
    let upcoming: [FlightDisplayModel]
    let recentCompleted: [FlightDisplayModel]
    let earlierToday: [FlightDisplayModel]

    var isEmpty: Bool {
        active.isEmpty &&
        upcoming.isEmpty &&
        recentCompleted.isEmpty &&
        earlierToday.isEmpty
    }
}

// MARK: - Preview

struct FlightListView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            FlightListView()
        }
    }
}
