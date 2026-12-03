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
                        .fill(Color.blue.opacity(0.15))

                    // Filled trail
                    Capsule()
                        .fill(Color.blue.opacity(0.40))
                        .frame(width: planeX)

                    // Plane icon moving right
                    Image(systemName: "airplane")
                        .font(.caption2)
                        .foregroundColor(.blue)
                        .offset(
                            x: min(max(planeX - 6, 0), width - 12),
                            y: -2
                        )
                }
            }
            .frame(width: 130, height: 10)
            .animation(.easeInOut(duration: 0.6), value: progress)

            if let label = label {
                Text(label)
                    .font(.caption.bold())
                    .foregroundColor(label == "LANDED" ? .green : .blue.opacity(0.8))
                    .frame(width: 60, alignment: .leading)
                    .transition(.opacity)
            }
        }
    }
}
