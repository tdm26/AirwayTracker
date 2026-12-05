//
//  AirportCardView.swift
//  Airwaytrack
//
//  Created by CodeU on 7/9/25.
//

import SwiftUI

/// Home screen card for the airport board: code, today's arrival and
/// departure counts, and the next arrival.
struct AirportCardView: View {
    let code: String
    let city: String
    let arrivals: Int
    let departures: Int
    var nextArrival: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "building.columns.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.accent.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(code)
                        .font(.system(.title2, design: .rounded).weight(.bold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text(city)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                Text("Flight board")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
            }

            HStack(spacing: 10) {
                counter(value: arrivals, label: "Arrivals", icon: "airplane.arrival", color: AppTheme.positive)
                counter(value: departures, label: "Departures", icon: "airplane.departure", color: AppTheme.accent)
            }

            if let nextArrival {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.warning)
                    Text("Next: \(nextArrival)")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(code), \(arrivals) arrivals, \(departures) departures today" + (nextArrival.map { ". Next: \($0)" } ?? ""))
        .accessibilityHint("Opens the flight board")
    }

    private func counter(value: Int, label: String, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(value)")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.primaryText)
                Text(localizing: label)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
