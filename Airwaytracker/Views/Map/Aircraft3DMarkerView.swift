//
//  Aircraft3DMarkerView.swift
//  Airwaytracker
//

import RealityKit
import SwiftUI

struct Aircraft3DMarkerView: View {
    let asset: AircraftRenderAsset
    let headingDegrees: Double
    let pitchDegrees: Double
    let rollDegrees: Double
    let mapHeadingDegrees: Double

    var body: some View {
        AircraftRealityViewRepresentable(
            asset: asset,
            headingDegrees: headingDegrees,
            pitchDegrees: pitchDegrees,
            rollDegrees: rollDegrees,
            mapHeadingDegrees: mapHeadingDegrees
        )
        .allowsHitTesting(false)
        .accessibilityLabel(asset.accessibilityLabel)
    }
}
