//
//  AircraftBadgeView.swift
//  Airwaytracker
//
//  A plane seen from above on a round badge ringed in its airline's color, for
//  the flat map and the search list.
//

import SwiftUI

struct AircraftBadgeView: View {
    let aircraft: Aircraft
    var mapHeadingDegrees: Double = 0
    var isSelected: Bool = false

    var body: some View {
        let brand = AirlineBrand.lookup(aircraft.callsign)
        let side: CGFloat = isSelected ? 46 : 40

        ZStack {
            Circle()
                .fill(.thinMaterial)
                .overlay(Circle().fill(brand.color.opacity(0.22)))
                .overlay(Circle().strokeBorder(brand.color, lineWidth: isSelected ? 3 : 2))
                .frame(width: side, height: side)

            AircraftSpriteView(
                model: aircraft.modelDescriptor,
                headingDegrees: (aircraft.displayHeading ?? 0) - mapHeadingDegrees
            )
            .frame(width: side * 0.96, height: side * 0.96)
        }
        .frame(width: side + 4, height: side + 4)
        .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
        .accessibilityLabel(brand.name.isEmpty ? "Aircraft" : "\(brand.name) aircraft")
    }
}
