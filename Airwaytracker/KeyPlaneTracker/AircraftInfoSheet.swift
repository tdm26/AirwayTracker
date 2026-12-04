//
//  AircraftInfoSheet.swift
//  Airwaytracker
//
//  Created by CodeU on 2/2/26.
//

import SwiftUI

struct AircraftInfoSheet: View {
    let info: AircraftInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {

            HStack(alignment: .firstTextBaseline) {
                Text(info.type)
                    .font(.title2.bold())
                Spacer()
                Text(info.name)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }

            Divider()

            infoRow("Seats", info.seats)
            infoRow("Wingspan", info.wingspan)
            infoRow("Speed", info.speed)
            infoRow("Engines", info.engines)

            Spacer(minLength: 0)
        }
        .padding()
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(localizing: label)
                .font(.subheadline.weight(.semibold))
                .frame(width: 90, alignment: .leading)

            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()
        }
    }
}
