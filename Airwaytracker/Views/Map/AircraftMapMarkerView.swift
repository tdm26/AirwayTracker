//
//  AircraftMapMarkerView.swift
//  Airwaytracker
//

import MapKit
import SwiftUI

/// A plane on the radar map: its picture (seen from the map camera's angle),
/// a ground shadow it rises above when the map is tilted, and a badge with
/// its flight phase.
struct AircraftMapMarkerView: View {
    let aircraft: Aircraft
    let phase: AircraftMapPhase
    let mapHeadingDegrees: Double
    let mapPitchDegrees: Double
    let isSelected: Bool
    let prefers3D: Bool
    /// "PHL → BGR" for the selected plane, when the route is known.
    var routeText: String? = nil
    /// Two `Aircraft` count as equal when they are the same plane, wherever it
    /// is, so SwiftUI could skip redrawing one that only turned or climbed.
    /// These values change with it.
    private let motion: [Double?]

    init(
        aircraft: Aircraft,
        phase: AircraftMapPhase,
        mapHeadingDegrees: Double,
        mapPitchDegrees: Double,
        isSelected: Bool,
        prefers3D: Bool,
        routeText: String? = nil
    ) {
        self.aircraft = aircraft
        self.phase = phase
        self.mapHeadingDegrees = mapHeadingDegrees
        self.mapPitchDegrees = mapPitchDegrees
        self.isSelected = isSelected
        self.prefers3D = prefers3D
        self.routeText = routeText
        motion = [
            aircraft.displayHeading, aircraft.altitude, aircraft.speedKnots,
            aircraft.verticalRateFPM, aircraft.headingChangeDegreesPerSecond
        ]
    }

    var body: some View {
        let side = Self.planeSide(for: aircraft, isSelected: isSelected, prefers3D: prefers3D)
        let lift = Self.liftHeight(for: aircraft, phase: phase, mapPitchDegrees: mapPitchDegrees, prefers3D: prefers3D)

        ZStack {
            if prefers3D {
                groundShadow(side: side, lift: lift)
            }

            plane(side: side)
                .overlay(alignment: .topTrailing) {
                    phaseBadge
                        .offset(x: prefers3D ? -side * 0.08 : 4, y: prefers3D ? side * 0.1 : -4)
                }
                .offset(y: -lift)
        }
        .frame(width: side, height: side + lift * 2)
        .overlay(alignment: .bottom) {
            if isSelected {
                selectedLabel
                    .fixedSize()
                    .offset(y: 20 - lift)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: lift)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    // MARK: Pieces

    @ViewBuilder
    private func plane(side: CGFloat) -> some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(phase.color.opacity(0.16))
                    .frame(width: side * 0.92, height: side * 0.92)
                Circle()
                    .strokeBorder(phase.color.opacity(0.9), lineWidth: 2)
                    .frame(width: side * 0.96, height: side * 0.96)
            }

            if prefers3D {
                // Thin ring in the airline's color so 3D planes are easy to tell apart.
                Circle()
                    .strokeBorder(AirlineBrand.lookup(aircraft.callsign).color.opacity(isSelected ? 0 : 0.75), lineWidth: 2)
                    .frame(width: side * 0.5, height: side * 0.5)
                    .allowsHitTesting(false)

                AircraftSpriteView(
                    model: aircraft.modelDescriptor,
                    headingDegrees: modelHeading - mapHeadingDegrees,
                    pitchDegrees: phase.isAirborne ? aircraft.estimatedPitchDegrees : 0,
                    rollDegrees: phase.isAirborne ? aircraft.estimatedRollDegrees : 0,
                    camera: .map(pitchDegrees: mapPitchDegrees),
                    gearDown: phase.gearDown
                )
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.28), radius: 3, x: 0, y: 2)
            } else {
                AircraftBadgeView(
                    aircraft: aircraft,
                    mapHeadingDegrees: mapHeadingDegrees,
                    isSelected: isSelected
                )
            }
        }
        .frame(width: side, height: side)
    }

    /// Where the plane actually is over the ground. Squashed by the map tilt,
    /// with a thin line up to the plane when it is lifted for altitude.
    private func groundShadow(side: CGFloat, lift: CGFloat) -> some View {
        let tilt = CGFloat(max(0.3, cos(min(75, max(0, mapPitchDegrees)) * .pi / 180)))
        let width = side * (phase.isAirborne ? 0.38 : 0.5)

        return ZStack(alignment: .bottom) {
            if lift > 8 {
                Rectangle()
                    .fill(Color.black.opacity(0.3))
                    .frame(width: 1, height: lift)
                    .offset(y: -width * tilt / 2)
            }

            Ellipse()
                .fill(Color.black.opacity(phase.isAirborne ? 0.18 : 0.3))
                .frame(width: width, height: width * tilt)
                .blur(radius: 1.5)
        }
        .frame(height: lift + width * tilt, alignment: .bottom)
        // Keeps the ellipse's center on the marker's center (the plane's
        // real position) while the line reaches up to the lifted plane.
        .offset(y: -lift / 2)
        .allowsHitTesting(false)
    }

    private var phaseBadge: some View {
        Image(systemName: phase.symbol)
            .font(.system(size: isSelected ? 10 : 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: isSelected ? 20 : 16, height: isSelected ? 20 : 16)
            .background(phase.color, in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2))
            .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 1)
            .allowsHitTesting(false)
    }

    private var selectedLabel: some View {
        HStack(spacing: 5) {
            Text(callsignText)
                .font(.caption2.weight(.bold))
            if let routeText {
                Text(routeText)
                    .font(.caption2.weight(.semibold))
            }
            Text(phase.title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(phase.color, in: Capsule())
            if let altitude = aircraft.altitudeLabel {
                Text(altitude)
                    .font(.caption2.monospacedDigit())
                    .opacity(0.85)
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.black.opacity(0.7), in: Capsule())
        .shadow(color: .black.opacity(0.24), radius: 4, x: 0, y: 2)
    }

    // MARK: Values

    private var callsignText: String {
        aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
    }

    private var accessibilityText: String {
        var parts = [callsignText, phase.title]
        if let altitude = aircraft.altitudeLabel { parts.append(altitude) }
        return parts.joined(separator: ", ")
    }

    private var modelHeading: Double {
        aircraft.displayHeading ?? 0
    }

    private static func planeSide(for aircraft: Aircraft, isSelected: Bool, prefers3D: Bool) -> CGFloat {
        guard prefers3D else { return isSelected ? 58 : 48 }
        let base: CGFloat = isSelected ? 84 : 66
        return (base * CGFloat(aircraft.shape.displayScale)).rounded()
    }

    /// How far the plane floats above its ground shadow: none when the map
    /// is flat or the plane is on the ground, more the higher it flies.
    private static func liftHeight(for aircraft: Aircraft, phase: AircraftMapPhase, mapPitchDegrees: Double, prefers3D: Bool) -> CGFloat {
        guard prefers3D, phase.isAirborne else { return 0 }
        let altitudeFraction: Double = min(max((aircraft.altitudeFeet ?? 0) / 35_000, 0), 1)
        let tilt: Double = sin(min(75, max(0, mapPitchDegrees)) * .pi / 180)
        // Round so small camera moves don't relayout every marker.
        let lift: Double = ((6 + 26 * altitudeFraction) * tilt / 2).rounded() * 2
        return CGFloat(lift)
    }
}

#if DEBUG
/// Made-up planes around Bangor on a real map, for the build check's pictures.
struct AircraftMarkerSampleView: View {
    let tilt: Double
    @State private var camera = MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8281), distance: 60_000)

    /// Callsign, type, km east, km north, heading, feet, knots, feet per minute, degrees per second.
    private static let samples: [(String, String, Double, Double, Double, Double, Double, Double, Double)] = [
        ("PDT5835", "E145", 0, 0, 330, 0, 0, 0, 0),
        ("JIA5120", "CRJ9", -6, -5, 330, 2_400, 150, -750, 0),
        ("RPA4412", "E75L", 5, 10, 20, 6_000, 260, 2_200, 1.5),
        ("AAY1402", "A320", -9, 6, 225, 9_000, 290, -1_200, -2),
        ("MXY310", "BCS3", 8, -8, 140, 12_000, 320, 1_800, 0),
        ("MAINE85", "K35R", -7, 15, 60, 18_000, 380, 0, 0),
        ("FDX1450", "B763", 8, 1, 270, 24_000, 440, -1_500, 0),
        ("UAE231", "B77W", -8, -14, 75, 37_000, 490, 0, 0),
        ("N208WC", "C208", 1, 17, 180, 4_000, 150, 0, 0),
        ("LIFE1", "EC35", 1, -12, 300, 1_200, 120, 0, 0)
    ]

    var body: some View {
        let center = CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8281)
        Map(initialPosition: .camera(MapCamera(centerCoordinate: center, distance: 60_000, heading: 0, pitch: tilt))) {
            ForEach(Self.samples, id: \.0) { sample in
                let plane = Aircraft(
                    icao24: sample.0,
                    callsign: sample.0,
                    typeCode: sample.1,
                    coordinate: CLLocationCoordinate2D(latitude: center.latitude + sample.3 / 111, longitude: center.longitude + sample.2 / 79),
                    altitude: sample.5 * 0.3048,
                    heading: sample.4,
                    speedKnots: sample.6,
                    verticalRateFPM: sample.7,
                    source: "Sample",
                    lastSeen: Date(),
                    headingChangeDegreesPerSecond: sample.8
                )
                Annotation("", coordinate: plane.coordinate) {
                    AircraftMapMarkerView(
                        aircraft: plane,
                        phase: AircraftMapPhase.resolve(for: plane, airport: center),
                        mapHeadingDegrees: camera.heading,
                        mapPitchDegrees: camera.pitch,
                        isSelected: sample.0 == "RPA4412",
                        prefers3D: true,
                        routeText: sample.0 == "RPA4412" ? "BGR → DCA" : nil
                    )
                }
            }
        }
        .onMapCameraChange(frequency: .continuous) { camera = $0.camera }
    }
}
#endif
