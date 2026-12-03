//
//  AircraftMapMarkerView.swift
//  Airwaytracker
//

import SwiftUI

struct AircraftMapMarkerView: View {
    let aircraft: Aircraft
    let mapHeadingDegrees: Double
    let isSelected: Bool
    let prefers3D: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(Color.blue.opacity(0.18))
                        .frame(width: prefers3D ? 68 : 54, height: prefers3D ? 68 : 54)

                    Circle()
                        .strokeBorder(Color.blue.opacity(0.88), lineWidth: 2)
                        .frame(width: prefers3D ? 72 : 58, height: prefers3D ? 72 : 58)
                }

                if prefers3D, let asset = aircraft.renderAsset {
                    Aircraft3DMarkerView(
                        asset: asset,
                        headingDegrees: renderHeading(for: asset.visualCalibration),
                        pitchDegrees: aircraft.estimatedPitchDegrees,
                        rollDegrees: aircraft.estimatedRollDegrees,
                        mapHeadingDegrees: mapHeadingDegrees
                    )
                    .frame(width: isSelected ? 94 : 82, height: isSelected ? 94 : 82)
                    .scaleEffect(isSelected ? 1.16 : 1.06)
                    .shadow(color: .black.opacity(0.42), radius: 6, x: 0, y: 3)
                } else {
                    PlaceholderAircraftMarkerView(
                        headingDegrees: aircraft.displayHeading ?? 0,
                        mapHeadingDegrees: mapHeadingDegrees,
                        isSelected: isSelected
                    )
                }
            }
            .frame(width: isSelected ? 88 : 66, height: isSelected ? 74 : 58)

            if isSelected {
                Text(labelText)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.68), in: Capsule())
                    .shadow(color: .black.opacity(0.24), radius: 4, x: 0, y: 2)
            }
        }
        .frame(width: isSelected ? 98 : 74, height: isSelected ? 98 : 74)
        .contentShape(Rectangle())
        .accessibilityLabel(labelText)
    }

    private var labelText: String {
        aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
    }

    private func renderHeading(for calibration: AircraftVisualCalibration) -> Double {
        aircraft.displayHeading
        ?? AircraftHeadingResolver.normalizeDegrees(
            calibration.noseDirectionAtZeroDegrees - calibration.extraYawCorrectionDegrees
        )
    }
}
