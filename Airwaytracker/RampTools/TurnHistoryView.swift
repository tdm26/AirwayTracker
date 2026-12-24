//
//  TurnHistoryView.swift
//  Airwaytracker
//
//  Your last 30 days of turns, from the timers saved on this phone.
//

import SwiftUI

struct TurnHistoryView: View {
    let history: TurnHistory
    @Environment(\.dismiss) private var dismiss

    init(records: [TurnaroundRecord]) {
        history = TurnHistory(records: records)
    }

    var body: some View {
        NavigationStack {
            List {
                if history.turns == 0 {
                    Text("No finished turns in the last 30 days. Start one with On block when an aircraft parks.")
                        .foregroundStyle(AppTheme.secondaryText)
                } else {
                    Section {
                        LabeledContent("Turns", value: "\(history.turns)")
                        if let typical = history.typical {
                            LabeledContent("Typical turn", value: RampFormat.duration(typical))
                        }
                        LabeledContent("On target", value: "\(history.onTarget)/\(history.turns)")
                        if history.withDeparture > 0 {
                            LabeledContent("Pushed on time", value: "\(history.pushedOnTime)/\(history.withDeparture)")
                        }
                    } footer: {
                        Text("Turns over 4 hours, such as overnight aircraft, are left out of the typical turn.")
                    }

                    if !history.reasons.isEmpty || history.lateWithoutReason > 0 {
                        Section("Why flights left late") {
                            ForEach(history.reasons) { line in
                                HStack {
                                    Text(localizing: line.reason.title)
                                    Spacer()
                                    count(line.count)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            if history.lateWithoutReason > 0 {
                                HStack {
                                    Text("No reason added")
                                    Spacer()
                                    count(history.lateWithoutReason)
                                }
                                .foregroundStyle(AppTheme.secondaryText)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }

                    if history.gates.count > 1 {
                        Section("Typical turn by gate") {
                            ForEach(history.gates) { line in
                                HStack {
                                    Text("Gate \(line.gate)")
                                    Spacer()
                                    Text(verbatim: "\(RampFormat.duration(line.typical)) (\(line.turns))")
                                        .monospacedDigit()
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Last 30 days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func count(_ value: Int) -> some View {
        Text(verbatim: "\(value)")
            .monospacedDigit()
            .foregroundStyle(AppTheme.secondaryText)
    }
}
