//
//  LogbookEditView.swift
//  Airwaytracker
//
//  Add or edit one logbook flight.
//

import SwiftUI
import UIKit

struct LogbookEditView: View {
    @State private var entry: LogbookEntry
    let isNew: Bool

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = LogbookStore.shared

    @State private var knowsDuration: Bool
    @State private var hours: Int
    @State private var minutes: Int

    init(entry: LogbookEntry, isNew: Bool) {
        _entry = State(initialValue: entry)
        self.isNew = isNew
        _knowsDuration = State(initialValue: entry.durationMinutes != nil)
        _hours = State(initialValue: (entry.durationMinutes ?? 0) / 60)
        _minutes = State(initialValue: (entry.durationMinutes ?? 0) % 60)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("I", selection: $entry.role) {
                        ForEach(LogbookEntry.Role.allCases) { role in
                            Text(role.title).tag(role)
                        }
                    }
                    .pickerStyle(.segmented)

                    DatePicker("Date", selection: $entry.date, displayedComponents: [.date, .hourAndMinute])
                }

                Section("Flight") {
                    codeField("Airline", text: $entry.airlineCode, prompt: "AA")
                    codeField("Flight number", text: $entry.flightNumber, prompt: "5891", keyboard: .numberPad)
                    codeField("From", text: $entry.originCode, prompt: "PHL")
                    codeField("To", text: $entry.destinationCode, prompt: "BGR")
                    if let miles = entry.distanceMiles {
                        LabeledContent("Distance", value: "\(Int(miles.rounded()).formatted()) mi")
                    }
                }

                Section("Aircraft") {
                    codeField("Type", text: $entry.aircraftType, prompt: "E175")
                    codeField("Tail", text: $entry.tailNumber, prompt: "N123AA")
                    codeField("Gate", text: $entry.gate, prompt: "3")
                }

                Section("Time") {
                    Toggle("I know the block time", isOn: $knowsDuration)
                    if knowsDuration {
                        Stepper("\(hours) h", value: $hours, in: 0...20)
                        Stepper("\(minutes) min", value: $minutes, in: 0...55, step: 5)
                    }
                }

                Section("Notes") {
                    TextField("Anything to remember", text: $entry.notes, axis: .vertical)
                        .lineLimit(2...6)
                }

                if !isNew {
                    Section {
                        Button("Delete from Logbook", role: .destructive) {
                            store.delete(entry)
                            dismiss()
                        }
                    }
                }
            }
            .appScreenBackground()
            .navigationTitle(isNew ? "Add to Logbook" : "Edit Flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                }
            }
        }
    }

    private var canSave: Bool {
        !entry.flightNumber.trimmingCharacters(in: .whitespaces).isEmpty
            || !entry.originCode.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func save() {
        var final = entry
        final.airlineCode = clean(final.airlineCode)
        final.flightNumber = clean(final.flightNumber)
        final.originCode = clean(final.originCode)
        final.destinationCode = clean(final.destinationCode)
        final.aircraftType = clean(final.aircraftType)
        final.tailNumber = clean(final.tailNumber)
        final.gate = final.gate.trimmingCharacters(in: .whitespacesAndNewlines)
        final.notes = final.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let total = hours * 60 + minutes
        final.durationMinutes = knowsDuration && total > 0 ? total : nil
        store.save(final)
        dismiss()
    }

    private func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private func codeField(
        _ title: String,
        text: Binding<String>,
        prompt: String,
        keyboard: UIKeyboardType = .asciiCapable
    ) -> some View {
        LabeledContent(title) {
            TextField(prompt, text: text)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
        }
    }
}
