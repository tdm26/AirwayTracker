//
//  FlightProgressBar.swift
//  Airwaytrack
//
//  Created by CodeU on 11/25/25.
//
import SwiftUI

struct FlightProgressBar: View {
    let progress: Double      // 0...1
    let label: String?        // nil = no text, else "%"/"LANDED"

    var body: some View {
        HStack(spacing: 6) {

            ZStack(alignment: .leading) {
                GeometryReader { geo in
                    let width   = geo.size.width
                    let clamped = max(0, min(progress, 1))
                    let planeX  = width * clamped

                    // Track
                    Capsule()
                        .fill(AppTheme.accent.opacity(0.15))

                    // Filled trail, brighter toward the plane.
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.accent.opacity(0.25), AppTheme.accent.opacity(0.75)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: planeX)

                    // Plane icon moving right
                    Image(systemName: "airplane")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.accent)
                        .offset(
                            x: min(max(planeX - 6, 0), width - 12),
                            y: -2
                        )
                }
            }
            // Shrinks when the card is short of room; a fixed width pushed cards
            // past the edges of the screen once the percentage showed.
            .frame(minWidth: 50, maxWidth: 130)
            .frame(height: 10)
            .animation(.easeInOut(duration: 0.6), value: progress)

            if let label = label {
                Text(label)
                    .font(.caption.bold())
                    .foregroundColor(labelColor(for: label))
                    // "CANCELLED" didn't fit in 60pt and was cut off.
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minWidth: 34, maxWidth: 60, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Flight progress")
        .accessibilityValue(label ?? "\(Int(max(0, min(progress, 1)) * 100)) percent")
    }

    private func labelColor(for label: String) -> Color {
        switch label {
        case "LANDED": return AppTheme.positive
        case "CANCELLED": return AppTheme.danger
        default: return AppTheme.accent
        }
    }
}
