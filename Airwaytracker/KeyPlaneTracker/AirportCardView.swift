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
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(code)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .foregroundStyle(AppTheme.primaryText)

                Text(city)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            HStack(spacing: 18) {
                counter(value: arrivals, label: "Arrivals", icon: "airplane.arrival", color: AppTheme.positive)
                counter(value: departures, label: "Departures", icon: "airplane.departure", color: AppTheme.accent)
            }

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .glassCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(code), \(arrivals) arrivals, \(departures) departures")
        .accessibilityHint("Opens the flight board")
    }

    private func counter(value: Int, label: String, icon: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text("\(value)")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(AppTheme.primaryText)
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
        }
    }
}
