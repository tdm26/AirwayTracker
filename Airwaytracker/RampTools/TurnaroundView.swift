//
//  TurnaroundView.swift
//  Airwaytracker
//
//  Turnaround timer for each gate: tap "On block" when the aircraft parks,
//  "Off block" at pushback. Shows how long the turn has run, the target, and
//  how long is left before the next departure from that gate is due.
//

import SwiftUI

struct TurnaroundView: View {
    @ObservedObject private var fetcher = FlightFetcher.shared
    @ObservedObject private var store = TurnaroundStore.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var showOtherGate = false
    @State private var otherGate = ""
    @State private var editing: TurnaroundRecord?
    @State private var checklist: TurnaroundRecord?
    @State private var pendingCancel: TurnaroundRecord?
    @State private var showHistory = false
    @State private var gateInUse = false

    private var arrivals: [RampArrival] { RampBoard.arrivals(from: fetcher) }
    private var departures: [RampDeparture] { RampBoard.departures(from: fetcher) }

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
                    targetCard

                    if !store.active.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("Turns in progress", systemImage: "timer")
                            ForEach(store.active) { record in
                                ActiveTurnCard(
                                    record: record,
                                    onOffBlock: { store.finish(record) },
                                    onChecklist: { checklist = record },
                                    onEdit: { editing = record },
                                    onCancel: { pendingCancel = record }
                                )
                            }
                        }
                    }

                    gatesSection

                    if !store.finishedToday.isEmpty {
                        historySection
                    }

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, AppTheme.screenPadding)
                .padding(.top, 8)
            }
            .refreshable { fetcher.fetchBGR() }
        }
        .navigationTitle("Turnarounds")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showHistory = true } label: {
                    Image(systemName: "chart.bar.xaxis")
                }
                .accessibilityLabel("Turn history")
            }
        }
        .sheet(isPresented: $showHistory) {
            TurnHistoryView(records: store.records)
        }
        .confirmationDialog(
            "Cancel this turn?",
            isPresented: Binding(
                get: { pendingCancel != nil },
                set: { if !$0 { pendingCancel = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Cancel this turn", role: .destructive) {
                if let record = pendingCancel { store.delete(record) }
                pendingCancel = nil
            }
            Button("Keep it running", role: .cancel) { pendingCancel = nil }
        } message: {
            Text("Its times, checklist and bag counts will be deleted.")
        }
        .alert("That gate has a new turn", isPresented: $gateInUse) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("End the turn running there first.")
        }
        .onAppear {
            store.reload()
            fetcher.fetchBGRIfStale()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { store.reload() }
        }
        .alert("Start a turn at another gate", isPresented: $showOtherGate) {
            TextField("Gate number", text: $otherGate)
                .keyboardType(.numbersAndPunctuation)
            Button("On block") {
                let gate = otherGate.trimmingCharacters(in: .whitespacesAndNewlines)
                if !gate.isEmpty { startTurn(at: gate) }
                otherGate = ""
            }
            Button("Cancel", role: .cancel) { otherGate = "" }
        }
        .sheet(item: $checklist) { record in
            TurnChecklistSheet(recordID: record.id)
        }
        .sheet(item: $editing) { record in
            EditTurnSheet(record: record) { updated in
                // Only what this sheet edits: a step ticked from elsewhere
                // while it was open must stay.
                store.modify(updated.id) {
                    $0.onBlock = updated.onBlock
                    $0.targetMinutes = updated.targetMinutes
                    if $0.offBlock != nil, let offBlock = updated.offBlock {
                        $0.offBlock = max(offBlock, updated.onBlock)
                    }
                }
            }
        }
    }

    // MARK: Target

    private var targetCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper(value: $store.targetMinutes, in: 10...180, step: 5) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Target turn time")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                    Text("\(store.targetMinutes) min")
                        .font(.title2.bold())
                        .foregroundStyle(AppTheme.primaryText)
                }
            }
            .accessibilityValue("\(store.targetMinutes) minutes")

            if let average = store.averageToday {
                Text("Today: \(store.finishedToday.count) turns, average \(RampFormat.duration(average))")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)
            } else {
                Text("Tap On block when the aircraft parks and Off block at pushback. You can also end a turn from the Lock Screen widget.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard()
    }

    // MARK: Gates

    private func noGatesText(arrivals: [RampArrival], departures: [RampDeparture]) -> String {
        if fetcher.arrivals.isEmpty {
            return String(localized: "Loading the board. You can still start a turn with Other gate.")
        }
        if RampBoard.knownGates(arrivals: arrivals, departures: departures).isEmpty {
            return String(localized: "No gates are posted yet. You can still start a turn with Other gate.")
        }
        return String(localized: "Every gate on today's board has a turn running.")
    }

    private var gatesSection: some View {
        let arrivals = self.arrivals
        let departures = self.departures
        let gates = RampBoard.knownGates(arrivals: arrivals, departures: departures)
            .filter { store.activeTurn(atGate: $0) == nil }

        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Gates", systemImage: "door.left.hand.open") {
                Button("Other gate") { showOtherGate = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
            }

            if gates.isEmpty {
                InlineNotice(
                    text: noGatesText(arrivals: arrivals, departures: departures),
                    systemImage: "info.circle.fill",
                    color: AppTheme.accent
                )
            }

            ForEach(gates, id: \.self) { gate in
                GateIdleCard(
                    gate: gate,
                    arrival: nextArrival(toGate: gate, in: arrivals),
                    departure: RampBoard.nextDeparture(fromGate: gate, after: Date(), in: departures),
                    onBlock: { startTurn(at: gate) }
                )
            }
        }
    }

    /// The arrival most likely to be parking at this gate now: one that landed
    /// in the last 30 minutes, otherwise the next one due.
    private func nextArrival(toGate gate: String, in arrivals: [RampArrival]) -> RampArrival? {
        let now = Date()
        let key = TurnaroundShared.normalizedGate(gate)
        let atGate = arrivals.filter { arrival in
            guard let arrivalGate = arrival.gate,
                  TurnaroundShared.normalizedGate(arrivalGate) == key,
                  arrival.stage != .cancelled,
                  let time = arrival.referenceTime else { return false }
            return time > now.addingTimeInterval(-30 * 60)
        }
        return atGate.first
    }

    private func startTurn(at gate: String) {
        let now = Date()
        let arrival = nextArrival(toGate: gate, in: arrivals)
        let departure = RampBoard.nextDeparture(fromGate: gate, after: now, in: departures)
        store.start(gate: gate, arrival: arrival, departure: departure, at: now)
    }

    // MARK: History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Today's turns", systemImage: "list.bullet.clipboard")

            VStack(spacing: 0) {
                ForEach(store.finishedToday) { record in
                    FinishedTurnRow(record: record, onReason: { checklist = record })
                        .contextMenu {
                            Button("Checklist and bags") { checklist = record }
                            Button("Edit times") { editing = record }
                            Button("Put back in progress") {
                                if !store.reopen(record) { gateInUse = true }
                            }
                            Button("Delete", role: .destructive) { store.delete(record) }
                        }
                    if record.id != store.finishedToday.last?.id {
                        Divider().overlay(AppTheme.cardStroke)
                    }
                }
            }
            .glassCard(padding: 12)
        }
    }
}

// MARK: - Cards

private struct ActiveTurnCard: View {
    let record: TurnaroundRecord
    let onOffBlock: () -> Void
    let onChecklist: () -> Void
    let onEdit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let elapsed = record.elapsed(at: now)
            let target = TimeInterval(record.targetMinutes * 60)
            let over = elapsed > target
            let color = over ? AppTheme.danger : (elapsed > target * 0.8 ? AppTheme.warning : AppTheme.positive)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(record.gateLabel)
                        .font(.title3.bold())
                        .foregroundStyle(AppTheme.primaryText)
                    if let arrival = record.arrivalFlight {
                        Text(arrival)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer()
                    Menu {
                        Button("Change on-block time", action: onEdit)
                        Button("Cancel this turn", role: .destructive, action: onCancel)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .accessibilityLabel("More for \(record.gateLabel)")
                }

                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(record.onBlock, style: .timer)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(color)
                    Text("of \(record.targetMinutes) min")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Turn running \(RampFormat.duration(elapsed)) of \(record.targetMinutes) minutes")

                ProgressView(value: min(elapsed / max(target, 1), 1))
                    .tint(color)

                Text("On block \(RampFormat.time(record.onBlock))")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryText)

                if let departure = record.departureFlight, let time = record.scheduledDeparture {
                    let left = time.timeIntervalSince(now)
                    Text(left >= 0
                         ? "\(departure) departs \(RampFormat.time(time)), \(RampFormat.duration(left)) left"
                         : "\(departure) was due out at \(RampFormat.time(time)), \(RampFormat.duration(-left)) ago")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(left >= 0 ? AppTheme.secondaryText : AppTheme.danger)
                }

                Button(action: onChecklist) {
                    HStack(spacing: 8) {
                        Image(systemName: "checklist")
                            .foregroundStyle(AppTheme.accent)
                        if let next = record.nextStep {
                            Text("Next: \(Text(localizing: next.title))")
                        } else {
                            Text("Checklist done")
                        }
                        Spacer()
                        Text(verbatim: "\(record.stepsDone)/\(TurnStep.allCases.count)")
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(12)
                    .background(AppTheme.subtleFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onOffBlock) {
                    Label("Off block", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
            }
            .glassCard()
        }
    }
}

private struct GateIdleCard: View {
    let gate: String
    let arrival: RampArrival?
    let departure: RampDeparture?
    let onBlock: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Gate \(gate)")
                    .font(.headline)
                    .foregroundStyle(AppTheme.primaryText)

                if let arrival {
                    let now = Date()
                    Text("In: \(arrival.label) from \(arrival.origin) · \(arrival.stageText(at: now))")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                    if let time = arrival.gateTime ?? arrival.landingTime {
                        Text("At gate \(RampFormat.time(time)) (\(RampFormat.relative(time, now: now)))")
                            .font(.caption)
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                } else {
                    Text("No arrival due")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.tertiaryText)
                }

                if let departure, let time = departure.time {
                    Text("Out: \(departure.label) to \(departure.destination) at \(RampFormat.time(time))")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            Button(action: onBlock) {
                Text("On block")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.bordered)
            .tint(AppTheme.positive)
            .accessibilityLabel("On block at gate \(gate)")
        }
        .glassCard(padding: 14)
    }
}

private struct FinishedTurnRow: View {
    let record: TurnaroundRecord
    /// Opens the sheet where the reason for a late departure is picked.
    let onReason: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            times
            if let late = record.minutesLate() {
                Button(action: onReason) {
                    HStack(spacing: 6) {
                        Text("Left \(late) min late")
                        if let reason = record.delayReason {
                            Text(localizing: reason.title)
                        } else {
                            Text("Add reason").foregroundStyle(AppTheme.accent)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.warning)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
    }

    private var times: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text([record.gateLabel, record.arrivalFlight, record.departureFlight.map { "→ \($0)" }]
                        .compactMap { $0 }
                        .joined(separator: " · "))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                if let offBlock = record.offBlock {
                    Text("\(RampFormat.time(record.onBlock)) – \(RampFormat.time(offBlock))")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(RampFormat.duration(record.elapsed()))
                    .font(.subheadline.bold())
                    .foregroundStyle(AppTheme.primaryText)
                if let delta = record.minutesVersusTarget {
                    Text(delta > 0 ? "\(delta) min over" : (delta == 0 ? "on target" : "\(-delta) min under"))
                        .font(.caption)
                        .foregroundStyle(delta > 0 ? AppTheme.danger : AppTheme.positive)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct EditTurnSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var record: TurnaroundRecord
    let onSave: (TurnaroundRecord) -> Void

    init(record: TurnaroundRecord, onSave: @escaping (TurnaroundRecord) -> Void) {
        _record = State(initialValue: record)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(record.gateLabel) {
                    DatePicker("On block", selection: $record.onBlock, in: ...Date())
                    if record.offBlock != nil {
                        DatePicker(
                            "Off block",
                            selection: Binding(
                                get: { record.offBlock ?? Date() },
                                set: { record.offBlock = max($0, record.onBlock) }
                            ),
                            in: record.onBlock...Date()
                        )
                    }
                    Stepper("Target \(record.targetMinutes) min", value: $record.targetMinutes, in: 10...180, step: 5)
                }
            }
            .navigationTitle("Edit turn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(record)
                        dismiss()
                    }
                }
            }
        }
    }
}
