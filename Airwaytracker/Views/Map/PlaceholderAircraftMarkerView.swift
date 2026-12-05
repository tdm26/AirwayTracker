//
//  PlaceholderAircraftMarkerView.swift
//  Airwaytracker
//

import SwiftUI

struct PlaceholderAircraftMarkerView: View {
    let headingDegrees: Double
    let mapHeadingDegrees: Double
    let isSelected: Bool

    var body: some View {
        let visualRotation = AircraftVisualCalibrationStore.displayRotationDegrees(
            headingDegrees: headingDegrees,
            calibration: AircraftVisualCalibrationStore.calibration(for: AircraftVisualCalibration.default2D.assetName),
            mapCameraHeadingDegrees: mapHeadingDegrees
        )

        ZStack {
            Circle()
                .fill(isSelected ? Color.orange : Color.red)
                .frame(width: isSelected ? 36 : 32, height: isSelected ? 36 : 32)

            Image(systemName: "airplane")
                .font(.system(size: isSelected ? 18 : 16, weight: .semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(visualRotation))
        }
        .frame(width: isSelected ? 48 : 44, height: isSelected ? 48 : 44)
        .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
        .accessibilityLabel("Aircraft")
    }
}
