//
//  SkyLookUpView.swift
//  Airwaytracker
//
//  "Look Up": point the phone at the sky and the planes up there get a label
//  with who they are, how high and how far. Uses the same free live feeds as
//  the map, centered on where the person is standing. If no plane is in view,
//  an arrow points to the nearest one.
//

import CoreLocation
import SwiftUI
import UIKit
import simd

struct SkyLookUpView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var sensors = SkySensors()
    @StateObject private var camera = SkyCamera()
    /// Its own small feed around the person, so it works anywhere,
    /// not only around Bangor.
    @StateObject private var feed = AircraftDataFetcher(radiusNM: SkyLookUpView.searchRadiusNM)
    @ObservedObject private var routeService = FlightRouteService.shared

    @State private var selectedID: String?

    static let searchRadiusNM = 40.0
    /// Farther than this a plane is a dot you can't really see.
    private let maxDistanceMeters = 60_000.0
    private let maxLabels = 12

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let planes = visiblePlanes(in: size)

            ZStack {
                cameraBackground

                ForEach(planes.onScreen) { item in
                    SkyPlaneLabel(item: item,
                                  route: route(for: item.aircraft),
                                  isSelected: item.id == selectedID)
                        .position(item.labelPoint)
                        .onTapGesture { selectedID = item.id == selectedID ? nil : item.id }
                }

                VStack(spacing: 10) {
                    topBar
                    statusMessage
                    Spacer()
                    if let selected = selectedPlane(planes) {
                        SkyPlaneCard(item: selected, route: route(for: selected.aircraft)) {
                            selectedID = nil
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if planes.onScreen.isEmpty, let nearest = planes.nearestOffScreen {
                        SkyNearestHint(item: nearest)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .frame(width: size.width, height: size.height)
            .task(id: routeKey(planes)) {
                // Look up "from → to" for the closest few planes.
                for item in planes.all.prefix(6) {
                    await routeService.load(callsign: item.aircraft.callsign)
                }
            }
        }
        .ignoresSafeArea(edges: .all)
        .background(Color.black)
        .statusBarHidden()
        .onAppear(perform: start)
        .onDisappear(perform: stop)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { start() } else if phase == .background { stop() }
        }
        .onChange(of: sensors.location) { _, location in
            guard let location else { return }
            feed.updateQuery(center: location.coordinate, radiusNM: Self.searchRadiusNM)
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var cameraBackground: some View {
        if camera.state == .running {
            SkyCameraPreview(session: camera.session, device: camera.device)
                .ignoresSafeArea()
        } else {
            LinearGradient(colors: [Color(red: 0.05, green: 0.1, blue: 0.25), .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    private var topBar: some View {
        HStack {
            if let rotation = sensors.rotation,
               let heading = SkyProjection.cameraHeading(rotation: rotation) {
                Label("Facing \(SkyProjection.compassName(heading))", systemImage: "location.north.line.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close sky view")
        }
        .foregroundStyle(.white)
        .padding(.top, 54)
    }

    /// One short line telling the person what's going on, only when needed.
    @ViewBuilder
    private var statusMessage: some View {
        if let message = currentMessage {
            VStack(spacing: 8) {
                Text(message.text)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                if message.offersSettings {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                }
            }
            .foregroundStyle(.white)
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private struct Message {
        let text: String
        var offersSettings = false
    }

    private var currentMessage: Message? {
        if !sensors.motionAvailable {
            return Message(text: "This device doesn't have the compass this view needs.")
        }
        if sensors.locationState == .denied {
            return Message(text: "Allow location so we know which planes are above you.", offersSettings: true)
        }
        if camera.state == .denied {
            return Message(text: "Allow the camera to see planes over the live picture.", offersSettings: true)
        }
        if sensors.location == nil {
            return Message(text: "Finding where you are…")
        }
        if sensors.needsCompassCalibration {
            return Message(text: "Compass is unsure. Wave your phone in a figure 8 for a few seconds.")
        }
        if feed.aircrafts.isEmpty {
            return feed.lastRefresh == nil
                ? Message(text: "Looking for planes near you…")
                : Message(text: "No planes within \(Int(Self.searchRadiusNM * 1.15)) miles right now.")
        }
        return nil
    }

    // MARK: Data

    struct Placed: Identifiable {
        let aircraft: Aircraft
        let distanceMeters: Double
        let elevationDegrees: Double
        /// From the person to the plane: x east, y north, z up.
        let lineOfSight: SIMD3<Double>
        let isOnScreen: Bool
        let screenPoint: CGPoint
        var labelPoint: CGPoint
        let direction: CGVector

        var id: String { aircraft.icao24 }
    }

    struct PlaneSet {
        var all: [Placed] = []
        var onScreen: [Placed] = []
        var nearestOffScreen: Placed?
    }

    private func visiblePlanes(in size: CGSize) -> PlaneSet {
        guard let viewer = sensors.location, let rotation = sensors.rotation, size.width > 0 else {
            return PlaneSet()
        }

        let orientation = Self.interfaceOrientation
        let focal = SkyProjection.focalLength(screen: size,
                                              fieldOfViewDegrees: camera.fieldOfViewDegrees,
                                              imageAspect: camera.imageAspect)
        var placed: [Placed] = []

        for aircraft in feed.aircrafts {
            // Airborne planes only; parked and taxiing ones sit at the horizon.
            guard let altitude = aircraft.altitude, (aircraft.altitudeFeet ?? 0) >= 100 else { continue }

            let offset = SkyProjection.offset(from: viewer, to: aircraft.coordinate, altitudeMeters: altitude)
            let ground = (offset.x * offset.x + offset.y * offset.y).squareRoot()
            let distance = simd_length(offset)
            guard distance <= maxDistanceMeters else { continue }
            let elevation = atan2(offset.z, ground) * 180 / .pi
            guard elevation > -2 else { continue } // below the horizon

            let placement = SkyProjection.place(rotation * offset,
                                                orientation: orientation,
                                                size: size,
                                                focalLength: focal)
            let onScreen = placement.isInFront
                && placement.point.x > -20 && placement.point.x < size.width + 20
                && placement.point.y > 40 && placement.point.y < size.height - 40

            placed.append(Placed(aircraft: aircraft,
                                 distanceMeters: distance,
                                 elevationDegrees: elevation,
                                 // `offset` is x north, y west.
                                 lineOfSight: SIMD3(-offset.y, offset.x, offset.z),
                                 isOnScreen: onScreen,
                                 screenPoint: placement.point,
                                 labelPoint: placement.point,
                                 direction: placement.direction))
        }

        placed.sort { $0.distanceMeters < $1.distanceMeters }

        var result = PlaneSet(all: placed)
        result.onScreen = spreadOut(placed.filter(\.isOnScreen), in: size)
        result.nearestOffScreen = placed.first { !$0.isOnScreen }
        return result
    }

    /// Nearest planes get their spot first; a label that would cover another
    /// one moves down a little, and is dropped if there's no room.
    private func spreadOut(_ items: [Placed], in size: CGSize) -> [Placed] {
        let labelSize = CGSize(width: 150, height: 54)
        var taken: [CGRect] = []
        var kept: [Placed] = []

        for var item in items {
            if kept.count >= maxLabels { break }
            var point = CGPoint(x: min(max(item.screenPoint.x, labelSize.width / 2 + 4),
                                       size.width - labelSize.width / 2 - 4),
                                y: item.screenPoint.y)
            var placed = false
            for _ in 0..<4 {
                let rect = CGRect(x: point.x - labelSize.width / 2, y: point.y - labelSize.height / 2,
                                  width: labelSize.width, height: labelSize.height)
                if !taken.contains(where: { $0.intersects(rect) }) {
                    taken.append(rect)
                    placed = true
                    break
                }
                point.y += labelSize.height + 4
            }
            guard placed else { continue }
            item.labelPoint = point
            kept.append(item)
        }
        return kept
    }

    private func selectedPlane(_ planes: PlaneSet) -> Placed? {
        guard let selectedID else { return nil }
        return planes.all.first { $0.id == selectedID }
    }

    private func route(for aircraft: Aircraft) -> FlightRoute? {
        guard let route = routeService.route(for: aircraft.callsign),
              route.isPlausible(for: aircraft.coordinate) else { return nil }
        return route
    }

    private func routeKey(_ planes: PlaneSet) -> String {
        planes.all.prefix(6).compactMap(\.aircraft.callsign).joined(separator: ",")
    }

    private static var interfaceOrientation: UIInterfaceOrientation {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .interfaceOrientation ?? .portrait
    }

    // MARK: Lifecycle

    private func start() {
        sensors.start()
        camera.start()
        feed.beginUpdates()
    }

    private func stop() {
        sensors.stop()
        camera.stop()
        feed.endUpdates()
    }
}

// MARK: - Labels

private enum SkyFormat {
    static func name(_ aircraft: Aircraft) -> String {
        let callsign = aircraft.callsign?.trimmingCharacters(in: .whitespaces) ?? ""
        if !callsign.isEmpty { return callsign }
        return aircraft.registration ?? aircraft.icao24.uppercased()
    }

    static func miles(_ meters: Double) -> String {
        Units.distance(meters: meters)
    }

    static func altitude(_ aircraft: Aircraft) -> String {
        aircraft.altitudeLabel ?? "Low"
    }

    static func trend(_ aircraft: Aircraft) -> (text: String, symbol: String) {
        let rate = aircraft.verticalRateFPM ?? 0
        if rate > 300 { return ("Climbing", "arrow.up.right") }
        if rate < -300 { return ("Descending", "arrow.down.right") }
        return ("Level", "arrow.right")
    }
}

private struct SkyPlaneLabel: View {
    let item: SkyLookUpView.Placed
    let route: FlightRoute?
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                // Drawn the way it looks from where you stand.
                AircraftSpriteView(aircraft: item.aircraft, seenAlong: item.lineOfSight)
                    .frame(width: 40, height: 40)
                    .padding(.vertical, -8)
                Text(SkyFormat.name(item.aircraft))
                    .font(.subheadline.weight(.bold))
            }
            Text(route?.label ?? "\(SkyFormat.altitude(item.aircraft)) · \(SkyFormat.miles(item.distanceMeters))")
                .font(.caption2.weight(.medium))
                .opacity(0.9)
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            (isSelected ? Color.blue : Color.black).opacity(0.62),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.white.opacity(isSelected ? 0.9 : 0.35), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows details for this plane")
    }
}

private struct SkyPlaneCard: View {
    let item: SkyLookUpView.Placed
    let route: FlightRoute?
    let onClose: () -> Void

    var body: some View {
        let aircraft = item.aircraft
        let trend = SkyFormat.trend(aircraft)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                AircraftSpriteView(aircraft: aircraft, seenAlong: item.lineOfSight)
                    .frame(width: 84, height: 84)
                    .padding(.vertical, -14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(SkyFormat.name(aircraft))
                        .font(.title3.weight(.bold))
                    if let subtitle = [aircraft.operatorName, aircraft.typeDescription ?? aircraft.typeCode]
                        .compactMap({ $0 }).first {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close details")
            }

            if let route {
                Label("\(route.origin.city.isEmpty ? route.origin.code : route.origin.city) → \(route.destination.city.isEmpty ? route.destination.code : route.destination.city)",
                      systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.subheadline.weight(.semibold))
            }

            HStack(spacing: 0) {
                fact("Height", SkyFormat.altitude(aircraft))
                fact("Away", SkyFormat.miles(item.distanceMeters))
                fact("Speed", aircraft.speedKnots.map { Units.speed(knots: $0) } ?? "–")
            }

            Label(trend.text, systemImage: trend.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(localizing: title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shown when no plane is in the picture: an arrow toward the nearest one.
private struct SkyNearestHint: View {
    let item: SkyLookUpView.Placed

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.up.circle.fill")
                .font(.system(size: 34))
                .rotationEffect(.radians(atan2(item.direction.dx, -item.direction.dy)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Nearest plane: \(SkyFormat.name(item.aircraft))")
                    .font(.subheadline.weight(.semibold))
                Text("\(SkyFormat.miles(item.distanceMeters)) away · \(SkyFormat.altitude(item.aircraft)). Turn the way the arrow points.")
                    .font(.caption)
                    .opacity(0.9)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
