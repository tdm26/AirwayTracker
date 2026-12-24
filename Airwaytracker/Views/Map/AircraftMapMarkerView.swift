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
    /// Map scale, from PlaneMapZoom.
    let metersPerPoint: Double
    /// Satellite pictures are dark and busy; planes get a light edge there.
    let isOnImagery: Bool
    /// "PHL → BGR" for the selected plane, when the route is known.
    var routeText: String? = nil
    /// Two `Aircraft` count as equal when they are the same plane, wherever it
    /// is, so SwiftUI could skip redrawing one that only turned or climbed.
    /// These values change with it.
    private let motion: [Double?]
    @Environment(\.colorScheme) private var colorScheme

    init(
        aircraft: Aircraft,
        phase: AircraftMapPhase,
        mapHeadingDegrees: Double,
        mapPitchDegrees: Double,
        isSelected: Bool,
        prefers3D: Bool,
        metersPerPoint: Double,
        isOnImagery: Bool = false,
        routeText: String? = nil
    ) {
        self.aircraft = aircraft
        self.phase = phase
        self.mapHeadingDegrees = mapHeadingDegrees
        self.mapPitchDegrees = mapPitchDegrees
        self.isSelected = isSelected
        self.prefers3D = prefers3D
        self.metersPerPoint = metersPerPoint
        self.isOnImagery = isOnImagery
        self.routeText = routeText
        motion = [
            aircraft.displayHeading, aircraft.altitude, aircraft.speedKnots,
            aircraft.verticalRateFPM, aircraft.headingChangeDegreesPerSecond
        ]
    }

    var body: some View {
        let zoomScale = PlaneMapZoom.scale(metersPerPoint: metersPerPoint)
        let side = planeSide(zoomScale: zoomScale)
        let lift = Self.liftHeight(for: aircraft, phase: phase, mapPitchDegrees: mapPitchDegrees, prefers3D: prefers3D, zoomScale: zoomScale)

        ZStack {
            if prefers3D {
                groundShadow(side: side, lift: lift)
            }

            plane(side: side)
                .overlay(alignment: .topTrailing) {
                    phaseBadge
                        .scaleEffect(isSelected ? CGFloat(1) : CGFloat(max(0.75, zoomScale)))
                        .offset(x: prefers3D ? -side * 0.08 : 4, y: prefers3D ? side * 0.1 : -4)
                }
                .offset(y: -lift)
        }
        // Small planes stay easy to tap.
        .frame(width: max(side, 40), height: max(side, 40) + lift * 2)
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
                AircraftSpriteView(
                    model: aircraft.modelDescriptor,
                    headingDegrees: modelHeading - mapHeadingDegrees,
                    pitchDegrees: phase.isAirborne ? aircraft.estimatedPitchDegrees : 0,
                    rollDegrees: phase.isAirborne ? aircraft.estimatedRollDegrees : 0,
                    camera: .map(pitchDegrees: mapPitchDegrees),
                    gearDown: phase.gearDown
                )
                .frame(width: side, height: side)
                .shadow(color: .white.opacity(needsLightEdge ? 0.75 : 0), radius: needsLightEdge ? 1.5 : 0)
            } else {
                AircraftBadgeView(
                    aircraft: aircraft,
                    mapHeadingDegrees: mapHeadingDegrees,
                    isSelected: isSelected
                )
                .scaleEffect(isSelected ? CGFloat(1) : CGFloat(PlaneMapZoom.scale(metersPerPoint: metersPerPoint)))
            }
        }
        .frame(width: side, height: side)
    }

    /// The plane's own shadow on the ground, where it really is, with a thin
    /// line up to the plane when the tilted map lifts it for its altitude.
    private func groundShadow(side: CGFloat, lift: CGFloat) -> some View {
        // Sun from the upper left: on a flat map the shadow slides out from
        // under the plane instead.
        let slide: CGFloat = phase.isAirborne ? 4 : 1.5

        return ZStack {
            AircraftSpriteView(
                model: aircraft.modelDescriptor,
                headingDegrees: modelHeading - mapHeadingDegrees,
                camera: .map(pitchDegrees: mapPitchDegrees)
            )
            .frame(width: side, height: side)
            .brightness(-1)
            .opacity(phase.isAirborne ? 0.26 : 0.4)
            .blur(radius: phase.isAirborne ? 1.5 : 1)
            .offset(x: slide, y: slide)

            if lift > 8 {
                Rectangle()
                    .fill(Color.black.opacity(0.3))
                    .frame(width: 1, height: lift)
                    .offset(y: -lift / 2)
            }
        }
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

    private var needsLightEdge: Bool { isOnImagery || colorScheme == .dark }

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

    private func planeSide(zoomScale: Double) -> CGFloat {
        guard prefers3D else { return isSelected ? 58 : 48 * CGFloat(zoomScale) }
        // The plane you picked stays big at every zoom.
        let side = aircraft.shape.mapSide(base: isSelected ? 84 : 66, metersPerPoint: isSelected ? min(metersPerPoint, 120) : metersPerPoint)
        return CGFloat(side)
    }

    /// How far the plane floats above its ground shadow: none when the map
    /// is flat or the plane is on the ground, more the higher it flies.
    private static func liftHeight(for aircraft: Aircraft, phase: AircraftMapPhase, mapPitchDegrees: Double, prefers3D: Bool, zoomScale: Double) -> CGFloat {
        guard prefers3D, phase.isAirborne else { return 0 }
        let altitudeFraction: Double = min(max((aircraft.altitudeFeet ?? 0) / 35_000, 0), 1)
        let tilt: Double = sin(min(75, max(0, mapPitchDegrees)) * .pi / 180)
        // Round so small camera moves don't relayout every marker.
        let lift: Double = ((6 + 26 * altitudeFraction) * tilt * zoomScale / 2).rounded() * 2
        return CGFloat(lift)
    }
}

#if DEBUG
/// Made-up planes around Bangor on a real map, for the build check's pictures.
struct AircraftMarkerSampleView: View {
    let tilt: Double
    let distance: Double
    let isOnImagery: Bool
    @State private var camera: MapCamera
    @State private var mapHeight: Double = 800

    init(tilt: Double, distance: Double = 60_000, isOnImagery: Bool = false) {
        self.tilt = tilt
        self.distance = distance
        self.isOnImagery = isOnImagery
        _camera = State(initialValue: MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8281), distance: distance))
        RegionalPartners.shared.update(board: [("AA", "4412")])
    }

    /// Callsign, type, km east, km north, heading, feet, knots, feet per minute, degrees per second.
    private static let samples: [(String, String, Double, Double, Double, Double, Double, Double, Double)] = [
        ("PDT5835", "E145", 0, 0, 330, 0, 0, 0, 0),
        ("JIA5120", "CRJ9", -6, -5, 330, 2_400, 150, -750, 0),
        ("RPA4412", "E75L", 5, 10, 20, 6_000, 260, 2_200, 1.5),
        ("EIN105", "A333", -3, 4, 225, 9_000, 290, -1_200, -2),
        ("MXY310", "BCS3", 8, -8, 140, 12_000, 320, 1_800, 0),
        ("MAINE85", "K35R", -7, 15, 60, 18_000, 380, 0, 0),
        ("VIR45", "A35K", 2, -6, 270, 24_000, 440, -1_500, 0),
        ("UAE231", "B77W", -8, -14, 75, 37_000, 490, 0, 0),
        ("N208WC", "C208", 1, 17, 180, 4_000, 150, 0, 0),
        ("LIFE1", "EC35", 1, -12, 300, 1_200, 120, 0, 0)
    ]

    var body: some View {
        let center = CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8281)
        Map(initialPosition: .camera(MapCamera(centerCoordinate: center, distance: distance, heading: 0, pitch: tilt))) {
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
                        metersPerPoint: PlaneMapZoom.metersPerPoint(cameraDistance: camera.distance, viewHeight: mapHeight),
                        isOnImagery: isOnImagery,
                        routeText: sample.0 == "RPA4412" ? "BGR → DCA" : nil
                    )
                }
            }
        }
        .mapStyle(isOnImagery ? .imagery : .standard)
        .onMapCameraChange(frequency: .continuous) { camera = $0.camera }
        .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { mapHeight = $0 }
    }
}
#endif
