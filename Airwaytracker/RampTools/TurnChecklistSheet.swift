//
//  TurnChecklistSheet.swift
//  Airwaytracker
//
//  Tick off the ground work of a turn, count bags and leave a note. Every
//  change is saved right away, so it's safe to lock the phone in between.
//

import SwiftUI

struct TurnChecklistSheet: View {
    let recordID: UUID

    @ObservedObject private var store = TurnaroundStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @FocusState private var noteFocused: Bool

    private var record: TurnaroundRecord? { store.records.first { $0.id == recordID } }

    var body: some View {
        NavigationStack {
            Form {
                if let record {
                    if let late = record.minutesLate() {
                        delaySection(record, minutesLate: late)
                    }

                    Section {
                        ForEach(TurnStep.allCases) { step in
                            stepRow(step, record: record)
                        }
                    } footer: {
                        Text("A reminder only. Your airline's procedures come first.")
                    }

                    Section("Bags") {
                        bagStepper("Unloaded", value: record.bagsOff) { count in
                            store.modify(recordID) { $0.bagsOff = count }
                        }
                        bagStepper("Loaded", value: record.bagsOn) { count in
                            store.modify(recordID) { $0.bagsOn = count }
                        }
                    }

                    Section {
                        TextField("Late fuel, gate-checked bags…", text: $note, axis: .vertical)
                            .focused($noteFocused)
                            .lineLimit(1...4)
                    } header: {
                        Text("Note")
                    } footer: {
                        Text("Bags and notes are included in your shift summary.")
                    }
                } else {
                    Text("This turn was removed.")
                }
            }
            .navigationTitle(Text(verbatim: record?.gateLabel ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { note = record?.note ?? "" }
        .onChange(of: noteFocused) { if !noteFocused { saveNote() } }
        .onDisappear(perform: saveNote)
    }

    private func delaySection(_ record: TurnaroundRecord, minutesLate: Int) -> some View {
        Section {
            Picker("Reason", selection: Binding(
                get: { record.delayReason },
                set: { reason in store.modify(recordID) { $0.delayReason = reason } }
            )) {
                Text("Not set").tag(DelayReason?.none)
                ForEach(DelayReason.allCases) { reason in
                    Text(localizing: reason.title).tag(DelayReason?.some(reason))
                }
            }
            .pickerStyle(.navigationLink)
            if let reason = record.delayReason {
                LabeledContent("Closest IATA code", value: reason.iataCode)
            }
        } header: {
            Text("\(minutesLate) min late")
        } footer: {
            Text("Your airline may use its own delay codes.")
        }
    }

    private func stepRow(_ step: TurnStep, record: TurnaroundRecord) -> some View {
        let doneAt = record.steps?[step.rawValue]
        return Button {
            Haptics.tap()
            store.modify(recordID) { $0.toggle(step) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: step.symbol)
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(localizing: step.title)
                    .foregroundStyle(doneAt == nil ? AppTheme.primaryText : AppTheme.secondaryText)
                Spacer()
                if let doneAt {
                    Text(verbatim: RampFormat.time(doneAt))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Image(systemName: doneAt == nil ? "circle" : "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(doneAt == nil ? AppTheme.tertiaryText : AppTheme.positive)
                    .accessibilityHidden(true)
            }
            // Big enough to hit with gloves on.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(doneAt == nil ? [] : .isSelected)
    }

    private func bagStepper(_ title: LocalizedStringKey, value: Int?, onChange: @escaping (Int) -> Void) -> some View {
        Stepper(
            value: Binding(get: { value ?? 0 }, set: onChange),
            in: 0...400
        ) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "\(value ?? 0)")
                    .font(.title3.bold())
                    .monospacedDigit()
            }
        }
    }

    private func saveNote() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let record, trimmed != (record.note ?? "") else { return }
        store.modify(recordID) { $0.note = trimmed.isEmpty ? nil : trimmed }
    }
}
