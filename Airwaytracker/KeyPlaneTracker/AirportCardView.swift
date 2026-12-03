//
//  AirportCardView.swift
//  Airwaytrack
//
//  Created by CodeU on 7/9/25.
//

import SwiftUI

struct AirportCardView: View {
    let code: String
    let city: String
    let arrivals: Int
    let departures: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {

            Text(code)
                .font(.title)
                .fontWeight(.bold)

            Text(city)
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            HStack(spacing: 16) {

                HStack(spacing: 4) {
                    Text("Arrivals")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(.green)

                    Text("\(arrivals)")
                        .font(.caption)
                }

                HStack(spacing: 4) {
                    Text("Departures")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(.blue)

                    Text("\(departures)")
                        .font(.caption)
                }
            }

        }
        .padding()
        .frame(width: 180, height: 110)
        .background(.ultraThinMaterial)
        .cornerRadius(16)
    }
}
