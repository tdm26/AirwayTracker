//
//  MiniAircarftMapView.swift
//  Airwaytrack
//
//  Created by CodeU on 12/16/25.
//



import SwiftUI
import MapKit
import CoreLocation

// ------------------------------------------------------
// MARK: - MINI MAP (iOS 16–18)
// ------------------------------------------------------

struct MiniAircraftMapView: View {
    let aircraft: Aircraft

    var body: some View {
        let region = miniMapRegion(for: aircraft)

        Group {
            if #available(iOS 17.0, *) {
                Map(position: .constant(.region(region))) {
                    Annotation("BGR", coordinate: .bgr) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Annotation(aircraft.callsign ?? aircraft.icao24,
                               coordinate: aircraft.coordinate) {
                        Image(systemName: "airplane")
                            .font(.headline)
                            .foregroundStyle(.blue)
                            .rotationEffect(.degrees(defaultAircraftRotation(for: aircraft)))
                    }
                }
            } else {
                LegacyMiniMap(region: region, aircraft: aircraft)
            }
        }
        .allowsHitTesting(false)
        .cornerRadius(12)
        // Height comes from the caller. A fixed 120pt here left a blank strip
        // inside the 160pt slot the flight card gives the map.
    }
}

@available(iOS, introduced: 16.0, deprecated: 17.0)
private struct LegacyMiniMap: View {
    @State var region: MKCoordinateRegion
    let aircraft: Aircraft

    var body: some View {
        Map(
            coordinateRegion: $region,
            interactionModes: [],
            annotationItems: [aircraft]
        ) { plane in
            MapAnnotation(coordinate: plane.coordinate) {
                Image(systemName: "airplane")
                    .rotationEffect(.degrees(defaultAircraftRotation(for: plane)))
            }
        }
    }
}

// ------------------------------------------------------
// MARK: - FULL MAP (tap from mini map)
// ------------------------------------------------------

struct FullAircraftMapView: View {
    let aircraft: Aircraft
    @Environment(\.dismiss) private var dismiss
    // Held in state (not .constant) so the user can pan and zoom the full map.
    @State private var position: MapCameraPosition

    init(aircraft: Aircraft) {
        self.aircraft = aircraft
        _position = State(initialValue: .region(fullMapRegion(for: aircraft)))
    }

    var body: some View {
        NavigationStack {
            Group {
                if #available(iOS 17.0, *) {
                    Map(position: $position) {
                        Annotation("BGR", coordinate: .bgr) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(.red)
                        }

                        Annotation(aircraft.callsign ?? aircraft.icao24,
                                   coordinate: aircraft.coordinate) {
                            Image(systemName: "airplane")
                                .font(.title3)
                                .foregroundStyle(.blue)
                                .rotationEffect(.degrees(defaultAircraftRotation(for: aircraft)))
                        }
                    }
                } else {
                    LegacyFullMap(aircraft: aircraft)
                }
            }
            .overlay(alignment: .bottom) {
                compactAircraftCard
                    .padding()
            }
            .navigationTitle("Live Radar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var compactAircraftCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "airplane")
                .rotationEffect(.degrees(defaultAircraftRotation(for: aircraft)))

            VStack(alignment: .leading, spacing: 2) {
                Text(aircraft.callsign ?? aircraft.icao24)
                    .font(.headline)

                Text(compactSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let speed = aircraft.speedKnots {
                Text("\(Int(speed.rounded())) kt")
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var compactSubtitle: String {
        let type = aircraft.typeCode?.trimmingCharacters(in: .whitespacesAndNewlines)
        let registration = aircraft.registration?.trimmingCharacters(in: .whitespacesAndNewlines)

        switch (type?.isEmpty == false ? type : nil, registration?.isEmpty == false ? registration : nil) {
        case let (.some(type), .some(registration)):
            return "\(type) • \(registration)"
        case let (.some(type), nil):
            return type
        case let (nil, .some(registration)):
            return registration
        default:
            return aircraft.icao24.uppercased()
        }
    }
}

@available(iOS, introduced: 16.0, deprecated: 17.0)
private struct LegacyFullMap: View {
    let aircraft: Aircraft
    @State private var region: MKCoordinateRegion

    init(aircraft: Aircraft) {
        self.aircraft = aircraft
        _region = State(initialValue: fullMapRegion(for: aircraft))
    }

    var body: some View {
        Map(
            coordinateRegion: $region,
            annotationItems: [aircraft]
        ) { plane in
            MapAnnotation(coordinate: plane.coordinate) {
                Image(systemName: "airplane")
                    .rotationEffect(.degrees(defaultAircraftRotation(for: plane)))
            }
        }
    }
}

private func defaultAircraftRotation(for aircraft: Aircraft) -> Double {
    AircraftVisualCalibrationStore.displayRotationDegrees(
        headingDegrees: aircraft.displayHeading ?? 0,
        calibration: .default2D,
        mapCameraHeadingDegrees: 0
    )
}

private enum MiniMapFocusMode {
    case routeOverview
    case airportApproach
    case runwayAndTaxi
    case gate
}

private func miniMapRegion(for aircraft: Aircraft) -> MKCoordinateRegion {
    switch miniMapFocusMode(for: aircraft) {
    case .gate:
        return MKCoordinateRegion(
            center: .bgr,
            latitudinalMeters: 1_400,
            longitudinalMeters: 1_400
        )
    case .runwayAndTaxi:
        return regionIncluding(
            aircraft.coordinate,
            .bgr,
            minMeters: 1_800,
            maxMeters: 3_200
        )
    case .airportApproach:
        return regionIncluding(
            aircraft.coordinate,
            .bgr,
            minMeters: 4_000,
            maxMeters: 14_000
        )
    case .routeOverview:
        return regionIncluding(
            aircraft.coordinate,
            .bgr,
            minMeters: 15_000,
            maxMeters: 50_000
        )
    }
}

private func fullMapRegion(for aircraft: Aircraft) -> MKCoordinateRegion {
    switch miniMapFocusMode(for: aircraft) {
    case .gate:
        return MKCoordinateRegion(
            center: aircraft.coordinate,
            latitudinalMeters: 1_200,
            longitudinalMeters: 1_200
        )
    case .runwayAndTaxi:
        return regionIncluding(
            aircraft.coordinate,
            .bgr,
            minMeters: 2_500,
            maxMeters: 8_000
        )
    case .airportApproach:
        return regionIncluding(
            aircraft.coordinate,
            .bgr,
            minMeters: 8_000,
            maxMeters: 25_000
        )
    case .routeOverview:
        return MKCoordinateRegion(
            center: aircraft.coordinate,
            latitudinalMeters: 35_000,
            longitudinalMeters: 35_000
        )
    }
}

private func miniMapFocusMode(for aircraft: Aircraft) -> MiniMapFocusMode {
    let distanceNM = distanceMeters(from: aircraft.coordinate, to: .bgr) / 1_852
    let speedKnots = aircraft.speedKnots ?? 0
    // Aircraft.altitude is in meters; convert before comparing against feet.
    let altitudeFeet = aircraft.altitude.map { $0 / 0.3048 } ?? .greatestFiniteMagnitude

    if distanceNM <= 1.5 && speedKnots < 35 {
        return .gate
    }

    if distanceNM <= 5 || (distanceNM <= 8 && altitudeFeet < 3_000) {
        return .runwayAndTaxi
    }

    if distanceNM <= 30 {
        return .airportApproach
    }

    return .routeOverview
}

private func regionIncluding(
    _ aircraftCoordinate: CLLocationCoordinate2D,
    _ airportCoordinate: CLLocationCoordinate2D,
    minMeters: CLLocationDistance,
    maxMeters: CLLocationDistance
) -> MKCoordinateRegion {
    let distance = distanceMeters(from: aircraftCoordinate, to: airportCoordinate)
    let spanMeters = min(max(distance * 1.65, minMeters), maxMeters)
    let canShowBothPoints = distance * 1.65 <= maxMeters
    let center = canShowBothPoints ? midpoint(aircraftCoordinate, airportCoordinate) : aircraftCoordinate

    return MKCoordinateRegion(
        center: center,
        latitudinalMeters: spanMeters,
        longitudinalMeters: spanMeters
    )
}

private func midpoint(
    _ lhs: CLLocationCoordinate2D,
    _ rhs: CLLocationCoordinate2D
) -> CLLocationCoordinate2D {
    CLLocationCoordinate2D(
        latitude: (lhs.latitude + rhs.latitude) / 2,
        longitude: (lhs.longitude + rhs.longitude) / 2
    )
}

private func distanceMeters(
    from lhs: CLLocationCoordinate2D,
    to rhs: CLLocationCoordinate2D
) -> CLLocationDistance {
    CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
        .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
}
