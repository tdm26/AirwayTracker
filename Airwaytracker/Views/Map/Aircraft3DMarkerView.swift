//
//  Aircraft3DMarkerView.swift
//  Airwaytracker
//
//  A plane drawn as a 3D model, seen from the same angle as the map camera.
//  Rotate the map and the model turns; tilt the map and you see it from the
//  side, like the outside view in a flight simulator.
//

import SwiftUI

struct Aircraft3DMarkerView: View {
    let model: AircraftModelDescriptor
    let headingDegrees: Double
    let pitchDegrees: Double
    let rollDegrees: Double
    let mapHeadingDegrees: Double
    var mapPitchDegrees: Double = 0
    var gearDown: Bool = false

    var body: some View {
        let key = AircraftSpriteKey(
            model: model,
            headingDegrees: headingDegrees,
            mapHeadingDegrees: mapHeadingDegrees,
            mapPitchDegrees: mapPitchDegrees,
            pitchDegrees: pitchDegrees,
            rollDegrees: rollDegrees,
            gearDown: gearDown
        )

        Group {
            if let image = AircraftSpriteRenderer.shared.image(for: key) {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                PlaceholderAircraftMarkerView(
                    headingDegrees: headingDegrees,
                    mapHeadingDegrees: mapHeadingDegrees,
                    isSelected: false
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
