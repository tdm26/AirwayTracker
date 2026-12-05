//
//  PlaceholderAircraftMarkerView.swift
//  Airwaytracker
//

import SwiftUI

struct PlaceholderAircraftMarkerView: View {
    let headingDegrees: Double
    let mapHeadingDegrees: Double
    let isSelected: Bool
    /// Callsign ("AAL1234") or airline name: the dot is drawn in that airline's color.
    var airline: String? = nil

    var body: some View {
        let visualRotation = AircraftVisualCalibrationStore.displayRotationDegrees(
            headingDegrees: headingDegrees,
            calibration: AircraftVisualCalibrationStore.calibration(for: AircraftVisualCalibration.default2D.assetName),
            mapCameraHeadingDegrees: mapHeadingDegrees
        )

        let brand = AirlineBrand.lookup(airline)

        ZStack {
            Circle()
                .fill(brand.color.gradient)
                .frame(width: isSelected ? 36 : 32, height: isSelected ? 36 : 32)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(isSelected ? 1 : 0.85), lineWidth: isSelected ? 2.5 : 1.5)
                )

            Image(systemName: "airplane")
                .font(.system(size: isSelected ? 18 : 16, weight: .semibold))
                .foregroundStyle(brand.foreground)
                .rotationEffect(.degrees(visualRotation))
        }
        .frame(width: isSelected ? 48 : 44, height: isSelected ? 48 : 44)
        .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
        .accessibilityLabel(brand.name.isEmpty ? "Aircraft" : "\(brand.name) aircraft")
    }
}
