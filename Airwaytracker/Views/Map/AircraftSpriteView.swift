//
//  AircraftSpriteView.swift
//  Airwaytracker
//
//  A plane drawn as a flat picture that turns, climbs, banks and tilts like a
//  3D one. Rotate the map and it turns; tilt the map and you see its side.
//

import MapKit
import SwiftUI
import simd

/// Which way a map is turned and tilted, so its planes can follow. Changes
/// only by a whole degree of turn or 5 degrees of tilt, to redraw less.
struct MapCameraAngle: Equatable {
    var heading: Double = 0
    var pitch: Double = 0

    func following(_ camera: MapCamera) -> MapCameraAngle {
        MapCameraAngle(heading: camera.heading.rounded(), pitch: (camera.pitch / 5).rounded() * 5)
    }
}

struct AircraftSpriteView: View {
    let model: AircraftModelDescriptor
    let headingDegrees: Double
    var pitchDegrees: Double = 0
    var rollDegrees: Double = 0
    var camera: AircraftSpriteCamera = .map(pitchDegrees: 0)
    var gearDown: Bool = false

    var body: some View {
        Group {
            if let sprite = AircraftSpriteRenderer.shared.sprite(
                model: model,
                headingDegrees: headingDegrees,
                pitchDegrees: pitchDegrees,
                rollDegrees: rollDegrees,
                camera: camera,
                gearDown: gearDown
            ) {
                Image(uiImage: sprite.image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .scaleEffect(x: sprite.placement.mirrored ? -1 : 1, y: 1)
                    .rotationEffect(.degrees(sprite.placement.rotationDegrees))
            } else {
                // SF Symbols' airplane points right, so turn it back a quarter.
                Image(systemName: "airplane")
                    .resizable()
                    .scaledToFit()
                    .padding(6)
                    .foregroundStyle(Color(uiColor: model.livery.tail.uiColor))
                    .rotationEffect(.degrees(headingDegrees - 90))
            }
        }
        // The picture and its turn change together; animating only the turn
        // would make the plane spin.
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension AircraftSpriteView {
    /// On a map; north-up and flat unless its camera angle is given.
    init(aircraft: Aircraft, map: MapCameraAngle = MapCameraAngle()) {
        self.init(
            model: aircraft.modelDescriptor,
            headingDegrees: (aircraft.displayHeading ?? 0) - map.heading,
            camera: .map(pitchDegrees: map.pitch)
        )
    }

    /// The way it looks from the ground. `line` points from the person to the
    /// plane: x east, y north, z up.
    init(aircraft: Aircraft, seenAlong line: SIMD3<Double>) {
        self.init(
            model: aircraft.modelDescriptor,
            headingDegrees: aircraft.displayHeading ?? 0,
            pitchDegrees: aircraft.estimatedPitchDegrees,
            rollDegrees: aircraft.estimatedRollDegrees,
            camera: .looking(along: line)
        )
    }

    /// Nose to the right, a little toward you: for flight details.
    static func portrait(typeCode: String?, typeDescription: String?, airline: String?, airlineName: String?) -> AircraftSpriteView {
        let shape = AircraftShape.resolve(typeCode: typeCode, typeDescription: typeDescription)
        return AircraftSpriteView(
            model: AircraftModelDescriptor(
                shape: shape,
                livery: AircraftLivery.resolve(callsign: airline, operatorName: airlineName, shape: shape)
            ),
            headingDegrees: 112,
            camera: .map(pitchDegrees: 72)
        )
    }
}

/// Every aircraft picture, to look at from any side (Radar Settings).
struct AircraftArtworkView: View {
    @State private var shape: AircraftShape = .e175
    @State private var airline = "AAL"
    @State private var heading = 45.0
    @State private var tilt = 55.0
    @State private var climb = 0.0
    @State private var bank = 0.0
    @State private var gearDown = false

    private let airlines = [
        ("AAL", "American"), ("DAL", "Delta"), ("UAL", "United"), ("JBU", "JetBlue"), ("AAY", "Allegiant"),
        ("MXY", "Breeze"), ("SWA", "Southwest"), ("FDX", "FedEx"), ("UPS", "UPS"), ("N1", "Private")
    ]

    var body: some View {
        Form {
            Section {
                AircraftSpriteView(
                    model: AircraftModelDescriptor(
                        shape: shape,
                        livery: AircraftLivery.resolve(callsign: airline, operatorName: nil, shape: shape)
                    ),
                    headingDegrees: heading,
                    pitchDegrees: climb,
                    rollDegrees: bank,
                    camera: .map(pitchDegrees: tilt),
                    gearDown: gearDown
                )
                .frame(height: 230)
                .frame(maxWidth: .infinity)
            }

            Section {
                Picker("Plane", selection: $shape) {
                    ForEach(AircraftShape.allCases) { Text($0.name).tag($0) }
                }
                Picker("Airline colors", selection: $airline) {
                    ForEach(airlines, id: \.0) { Text($0.1).tag($0.0) }
                }
                Toggle("Landing gear", isOn: $gearDown)
            }

            Section {
                slider("Heading", value: $heading, in: 0...360)
                slider("Map tilt", value: $tilt, in: 0...75)
                slider("Climb", value: $climb, in: -15...15)
                slider("Bank", value: $bank, in: -25...25)
            }
        }
        .navigationTitle("Aircraft Artwork")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func slider(_ title: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "\(Int(value.wrappedValue.rounded()))°").foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.subheadline)
            Slider(value: value, in: range) { Text(title) }
        }
    }
}
