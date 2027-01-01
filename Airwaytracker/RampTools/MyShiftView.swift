//
//  MyShiftView.swift
//  Airwaytracker
//
//  Only the arrivals you work: the ones landing during your shift (and, if you
//  choose, only at your gates), plus any flight you're tracking. Each shows its
//  stage and a countdown, and you can start the gate's turnaround from here.
//

import SwiftUI
import UserNotifications

struct MyShiftView: View {
    @ObservedObject private var fetcher = FlightFetcher.shared
    @ObservedObject private var store = TurnaroundStore.shared
    @ObservedObject private var trackedStore = TrackedFlightsStore.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var summary: ShiftSummary?

    private var shift: RampShift { store.shift ?? RampShift() }

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    OfflineBanner(message: "You're offline. Showing the last saved board.")

                    if store.shift == nil {
                        setupCard
                    }

                    RampWeatherCard(window: shift.window())

                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        content(now: context.date)
                    }

                    NavigationLink(destination: TurnaroundView()) {
                        HStack(spacing: 10) {
                            Image(systemName: "timer")
                                .foregroundStyle(AppTheme.accent)
                            Text(store.active.isEmpty
                                 ? "Turnaround timers"
                                 : "Turnaround timers · \(store.active.count) running")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.primaryText)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                        .glassCard(padding: 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if store.shift != nil {
                        Button(action: openSummary) {
                            HStack(spacing: 10) {
                                Image(systemName: "square.and.arrow.up.on.square")
                                    .foregroundStyle(AppTheme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Shift summary")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                    Text("Arrivals, turns and times, ready to share")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(AppTheme.tertiaryText)
                            }
                            .glassCard(padding: 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, AppTheme.screenPadding)
                .padding(.top, 8)
            }
            .refreshable {
                fetcher.fetchBGR()
                async let status: Void = AirportDelayService.shared.refresh(force: true)
                async let forecast: Void = RampWeatherService.shared.refresh(force: true)
                _ = await (status, forecast)
            }
        }
        .navigationTitle("My Shift")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel("Shift settings")
            }
        }
        .sheet(item: summaryBinding) { item in
            ShiftSummarySheet(summary: item.summary)
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            // Shift hours, gates or alert settings may have changed.
            RampArrivalAlerts.reschedule(from: fetcher, force: true)
        }) {
            ShiftSettingsSheet(
                shift: shift,
                knownGates: RampBoard.knownGates(
                    arrivals: RampBoard.arrivals(from: fetcher),
                    departures: RampBoard.departures(from: fetcher)
                )
            ) { updated in
                store.shift = updated
            }
        }
        .onAppear {
            store.reload()
            fetcher.fetchBGRIfStale()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                store.reload()
                fetcher.fetchBGR()
            }
        }
    }

    // MARK: Setup

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Set your shift", systemImage: "clock.badge.checkmark")
                .font(.headline)
                .foregroundStyle(AppTheme.primaryText)
            Text("Tell the app the hours you work and, if you like, your gates. This list, Siri and the Ramp widget will then show only your arrivals.")
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button("Set shift hours") { showSettings = true }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
        }
        .glassCard()
    }

    // MARK: List

    @ViewBuilder
    private func content(now: Date) -> some View {
        let board = RampBoard.arrivals(from: fetcher, now: now)
        let arrivals = RampBoard.shiftArrivals(
            board, shift: shift, trackedIDs: Set(trackedStore.myFlights.map(\.id)), now: now
        )
        let departures = RampBoard.departures(from: fetcher)
        let turns = RampBoard.plannedTurns(
            arrivals: board,
            departures: departures,
            targetMinutes: store.targetMinutes
        )
        let others = RampBoard.otherDepartures(
            departures, shift: shift,
            takenIDs: Set(arrivals.compactMap { turns[$0.id]?.departureID }), now: now
        )
        let window = shift.window(around: now)
        let toGo = arrivals.filter { ($0.gateTime ?? $0.landingTime ?? .distantPast) > now && $0.stage != .cancelled }

        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shift.isOnShift(at: now)
                     ? "On shift until \(RampFormat.time(window.end))"
                     : "Next shift \(Self.dayPrefix(window.start, now: now))\(RampFormat.time(window.start.addingTimeInterval(30 * 60))) – \(RampFormat.time(window.end))")
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.primaryText)
                Text(summaryLine(total: arrivals.count, toGo: toGo.count))
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                if !shift.gates.isEmpty {
                    Text("Gates \(shift.gates.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }

            if fetcher.arrivals.isEmpty, fetcher.lastFetchError == nil {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading the board…")
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .glassCard(padding: 14)
            } else if arrivals.isEmpty {
                InlineNotice(
                    text: "No arrivals on your shift yet. Check your hours and gates with the settings button.",
                    systemImage: "info.circle.fill",
                    color: AppTheme.accent
                )
            } else {
                ForEach(arrivals) { arrival in
                    ShiftArrivalRow(
                        arrival: arrival,
                        now: now,
                        isNext: arrival.id == toGo.first?.id,
                        plannedTurn: turns[arrival.id],
                        turnRunning: arrival.gate.flatMap { store.activeTurn(atGate: $0) } != nil,
                        onBlock: { startTurn(for: arrival, now: now) }
                    )
                }
            }

            if !others.isEmpty {
                Text("Also going out")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(others) { departure in
                        ShiftDepartureRow(departure: departure, now: now)
                        if departure.id != others.last?.id {
                            Divider().overlay(AppTheme.cardStroke)
                        }
                    }
                }
                .glassCard(padding: 14)
            }
        }
    }

    /// "" today, "Mon " on another day.
    static func dayPrefix(_ date: Date, now: Date) -> String {
        let calendar = RampShift.bangorCalendar
        guard !calendar.isDate(date, inSameDayAs: now) else { return "" }
        return calendar.shortStandaloneWeekdaySymbols[calendar.component(.weekday, from: date) - 1] + " "
    }

    private func summaryLine(total: Int, toGo: Int) -> String {
        switch total {
        case 0: return "No arrivals"
        case 1: return toGo == 1 ? "1 arrival, still to come" : "1 arrival, done"
        default: return "\(total) arrivals · \(toGo) still to come"
        }
    }

    private func openSummary() {
        store.reload()
        summary = ShiftSummary.make(
            shift: shift,
            arrivals: RampBoard.arrivals(from: fetcher),
            records: store.records
        )
    }

    /// ShiftSummary isn't Identifiable, so wrap it for `.sheet(item:)`.
    private var summaryBinding: Binding<IdentifiedSummary?> {
        Binding(
            get: { summary.map { IdentifiedSummary(summary: $0) } },
            set: { if $0 == nil { summary = nil } }
        )
    }

    private func startTurn(for arrival: RampArrival, now: Date) {
        guard let gate = arrival.gate else { return }
        let departure = RampBoard.nextDeparture(
            fromGate: gate,
            after: now,
            in: RampBoard.departures(from: fetcher)
        )
        store.start(gate: gate, arrival: arrival, departure: departure, at: now)
    }
}

private struct IdentifiedSummary: Identifiable {
    let summary: ShiftSummary
    var id: Date { summary.start }
}

// MARK: - Row

private struct ShiftArrivalRow: View {
    let arrival: RampArrival
    let now: Date
    let isNext: Bool
    let plannedTurn: PlannedTurn?
    let turnRunning: Bool
    let onBlock: () -> Void

    private var stage: ArrivalStage { arrival.stage(at: now) }

    private var stageColor: Color {
        switch stage {
        case .scheduled, .enroute:       return AppTheme.accent
        case .approaching:               return AppTheme.warning
        case .finalApproach, .cancelled: return AppTheme.danger
        case .landed, .taxiing, .atGate: return AppTheme.positive
        }
    }

    @ViewBuilder
    private func plannedTurnLines(_ turn: PlannedTurn) -> some View {
        Label {
            Text("Out as \(turn.label) to \(turn.destination) at \(RampFormat.time(turn.departs))")
        } icon: {
            Image(systemName: "airplane.departure")
        }
        .font(.caption)
        .foregroundStyle(AppTheme.secondaryText)

        if let ready = turn.readyLate {
            Label {
                Text("Tight turn: ready about \(RampFormat.time(ready))")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.warning)
        } else if turn.ground > 0 {
            Label {
                Text("\(RampFormat.duration(turn.ground)) on the ground")
            } icon: {
                Image(systemName: "timer")
            }
            .font(.caption)
            .foregroundStyle(AppTheme.secondaryText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: stage.symbol)
                    .foregroundStyle(stageColor)
                Text(arrival.label)
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)
                Text("from \(arrival.origin)")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Text(arrival.gateLabel ?? "Gate TBD")
                    .font(.subheadline.bold())
                    .foregroundStyle(arrival.gate == nil ? AppTheme.tertiaryText : AppTheme.primaryText)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(arrival.stageText(at: now))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stageColor)
                Spacer()
                if let target = arrival.countdownTarget(at: now) {
                    Text("\(target.label) \(RampFormat.duration(target.date.timeIntervalSince(now)))")
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.primaryText)
                }
            }

            HStack(spacing: 12) {
                if let landing = arrival.landingTime {
                    Label(RampFormat.time(landing), systemImage: "airplane.arrival")
                }
                if let gateTime = arrival.gateTime {
                    Label(RampFormat.time(gateTime), systemImage: "door.left.hand.open")
                }
                if !arrival.aircraftType.isEmpty {
                    Text(arrival.aircraftType)
                }
                Spacer()
                Text(arrival.isLive ? "Live" : arrival.source)
                    .foregroundStyle(arrival.isLive ? AppTheme.positive : AppTheme.tertiaryText)
            }
            .font(.caption)
            .foregroundStyle(AppTheme.secondaryText)

            if let turn = plannedTurn, !turnRunning {
                plannedTurnLines(turn)
            }

            if arrival.gate != nil, (stage == .landed || stage == .taxiing || stage == .atGate || stage == .finalApproach) {
                if turnRunning {
                    Label("Turn running at \(arrival.gateLabel ?? "the gate")", systemImage: "timer")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.positive)
                } else {
                    Button(action: onBlock) {
                        Label("On block · start turn", systemImage: "timer")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(AppTheme.positive)
                }
            }
        }
        .glassCard(padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                .stroke(isNext ? AppTheme.accent : Color.clear, lineWidth: 2)
        )
        .accessibilityElement(children: .contain)
    }
}

/// A departure with no arrival on this shift, such as the first flight out.
private struct ShiftDepartureRow: View {
    let departure: RampDeparture
    let now: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "airplane.departure")
                .foregroundStyle(departure.hasLeft ? AppTheme.positive : AppTheme.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(departure.label) to \(departure.destination)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                status
                    .font(.caption)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let time = departure.time ?? departure.scheduledTime {
                    Text(verbatim: RampFormat.time(time))
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.primaryText)
                }
                if let gate = departure.gate {
                    Text("Gate \(gate)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        if departure.isCancelled {
            Text("Cancelled").foregroundStyle(AppTheme.danger)
        } else if departure.hasLeft {
            Text("Departed").foregroundStyle(AppTheme.positive)
        } else if let time = departure.time, let booked = departure.scheduledTime, time.timeIntervalSince(booked) >= 60 {
            Text("Delayed from \(RampFormat.time(booked))").foregroundStyle(AppTheme.warning)
        } else {
            Text("On time").foregroundStyle(AppTheme.secondaryText)
        }
    }
}

// MARK: - Settings

private struct ShiftSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var shift: RampShift
    let knownGates: [String]
    let onSave: (RampShift) -> Void

    @AppStorage(RampArrivalAlerts.enabledKey) private var alertsEnabled = true
    @AppStorage(RampArrivalAlerts.leadMinutesKey) private var leadMinutes = RampArrivalAlerts.defaultLeadMinutes
    @AppStorage(RampArrivalAlerts.landingNowKey) private var landingNow = false
    @AppStorage(RampArrivalAlerts.shiftEndKey) private var shiftEndReminder = true
    @AppStorage(RampArrivalAlerts.changesKey) private var changeAlerts = true
    @AppStorage(RampWeatherAlerts.enabledKey) private var weatherWarnings = true

    init(shift: RampShift, knownGates: [String], onSave: @escaping (RampShift) -> Void) {
        _shift = State(initialValue: shift)
        self.knownGates = knownGates
        self.onSave = onSave
    }

    /// Gates to offer: the board's, plus any saved ones no longer on it.
    private var gateChoices: [String] {
        let all = Set(knownGates + shift.gates.map(TurnaroundShared.normalizedGate))
        return all.sorted { lhs, rhs in
            switch (Int(lhs), Int(rhs)) {
            case let (l?, r?): return l < r
            default: return lhs < rhs
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Starts", selection: timeBinding(\.startMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: timeBinding(\.endMinutes), displayedComponents: .hourAndMinute)
                } header: {
                    Text("Hours (Bangor time)")
                } footer: {
                    Text(shift.crossesMidnight
                         ? "Overnight shift: \(shift.hoursText). Arrivals from 30 minutes before you start are included."
                         : "\(shift.hoursText). Arrivals from 30 minutes before you start are included.")
                }

                Section {
                    if gateChoices.isEmpty {
                        Text("Gates appear here once the board has loaded.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(gateChoices, id: \.self) { gate in
                        Toggle("Gate \(gate)", isOn: gateBinding(gate))
                    }
                } header: {
                    Text("Your gates")
                } footer: {
                    Text("Leave all off to see every gate. Arrivals without a gate yet are always shown.")
                }

                Section {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { weekday in
                            dayButton(weekday)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } header: {
                    Text("Your days")
                } footer: {
                    Text("Tap the days your shift starts on. No days picked means every day.")
                }

                Section {
                    Toggle("Always show flights I'm tracking", isOn: $shift.includeTracked)
                }

                Section {
                    Toggle("Heads-up before landing", isOn: $alertsEnabled)
                    if alertsEnabled {
                        Picker("Alert me", selection: $leadMinutes) {
                            ForEach(RampArrivalAlerts.leadChoices, id: \.self) { minutes in
                                Text("\(minutes) min before").tag(minutes)
                            }
                        }
                        Toggle("Also when it lands", isOn: $landingNow)
                        Toggle("Gate changes, delays and cancellations", isOn: $changeAlerts)
                        Toggle("Weather warnings", isOn: $weatherWarnings)
                        Toggle("Shift summary reminder", isOn: $shiftEndReminder)
                    }
                } header: {
                    Text("Arrival alerts")
                } footer: {
                    Text("For arrivals on your shift and at your gates, for example \"AA 5891 lands in \(leadMinutes) min, Gate 3\". Times follow live radar when the app has it, and update each time the board refreshes.")
                }
                .onChange(of: alertsEnabled) {
                    if alertsEnabled { requestNotificationPermission() }
                }
            }
            // The shift is in Bangor time, whatever time zone the phone is set to.
            .environment(\.timeZone, RampShift.bangorTimeZone)
            .navigationTitle("Your shift")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(shift)
                        dismiss()
                    }
                }
            }
        }
    }

    private func dayButton(_ weekday: Int) -> some View {
        let isOn = shift.workdays?.contains(weekday) ?? false
        let calendar = Calendar.current
        return Button {
            Haptics.selection()
            var days = Set(shift.workdays ?? [])
            if isOn { days.remove(weekday) } else { days.insert(weekday) }
            shift.workdays = days.isEmpty ? nil : days.sorted()
        } label: {
            Text(verbatim: calendar.veryShortStandaloneWeekdaySymbols[weekday - 1])
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(isOn ? AppTheme.onAccent : AppTheme.primaryText)
                .background(isOn ? AppTheme.accent : AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
        }
        // Without this, a tap anywhere in the row presses every button in it.
        .buttonStyle(.borderless)
        .accessibilityLabel(calendar.standaloneWeekdaySymbols[weekday - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// DatePicker works in Dates; the shift stores minutes after midnight, Bangor time.
    private func timeBinding(_ keyPath: WritableKeyPath<RampShift, Int>) -> Binding<Date> {
        Binding(
            get: {
                let calendar = RampShift.bangorCalendar
                return calendar.startOfDay(for: Date()).addingTimeInterval(TimeInterval(shift[keyPath: keyPath] * 60))
            },
            set: { date in
                let parts = RampShift.bangorCalendar.dateComponents([.hour, .minute], from: date)
                shift[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func gateBinding(_ gate: String) -> Binding<Bool> {
        Binding(
            get: { shift.gates.contains { TurnaroundShared.normalizedGate($0) == gate } },
            set: { on in
                shift.gates.removeAll { TurnaroundShared.normalizedGate($0) == gate }
                if on { shift.gates.append(gate) }
                shift.gates.sort()
            }
        )
    }
}
