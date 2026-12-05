//
//  MapairplaneView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/10/25.
//

import Foundation
import SwiftUI
import MapKit
import CoreLocation

private enum AirlineFilterMode: String, CaseIterable, Identifiable {
    case operatingCarrierOnly
    case includeCodeshares

    var id: String { rawValue }

    var menuLabel: String {
        switch self {
        case .operatingCarrierOnly:
            return "Operating carrier only"
        case .includeCodeshares:
            return "Include codeshares"
        }
    }
}

private enum FlightDirectionRole: String {
    case inboundToSelectedAirport
    case outboundFromSelectedAirport
    case localNearSelectedAirport
    case unknown
}

private struct AirlineFilterMatch {
    let matches: Bool
    let reason: String
    let operatingCarrier: String
    let callsignPrefix: String
}

private enum AirlineFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case american = "American"
    case delta = "Delta"
    case united = "United"
    case southwest = "Southwest"
    case alaska = "Alaska"
    case jetBlue = "JetBlue"
    case spirit = "Spirit"
    case frontier = "Frontier"

    var id: String { rawValue }

    var menuLabel: String {
        switch self {
        case .all:
            return "All carriers"
        case .american:
            return "American Airlines"
        case .delta:
            return "Delta Air Lines"
        case .united:
            return "United Airlines"
        default:
            return rawValue
        }
    }

    private var primaryCallsignPrefixes: [String] {
        switch self {
        case .all:
            return []
        case .american:
            return ["AAL", "PDT", "ENY", "JIA", "PSA"]
        case .delta:
            return ["DAL", "EDV"]
        case .united:
            return ["UAL", "GJS", "ASH"]
        case .southwest:
            return ["SWA"]
        case .alaska:
            return ["ASA", "QXE"]
        case .jetBlue:
            return ["JBU"]
        case .spirit:
            return ["NKS"]
        case .frontier:
            return ["FFT"]
        }
    }

    private var explicitOperatorKeywords: [String] {
        switch self {
        case .all:
            return []
        case .american:
            return ["AMERICAN", "PIEDMONT", "ENVOY", "PSA AIRLINES"]
        case .delta:
            return ["DELTA", "ENDEAVOR"]
        case .united:
            return ["UNITED", "GOJET"]
        case .southwest:
            return ["SOUTHWEST"]
        case .alaska:
            return ["ALASKA", "HORIZON"]
        case .jetBlue:
            return ["JETBLUE"]
        case .spirit:
            return ["SPIRIT"]
        case .frontier:
            return ["FRONTIER"]
        }
    }

    private var codeshareOperatorKeywords: [String] {
        switch self {
        case .all:
            return []
        case .american:
            return ["AMERICAN EAGLE"]
        case .delta:
            return ["DELTA CONNECTION"]
        case .united:
            return ["UNITED EXPRESS"]
        case .alaska:
            return ["ALASKA HORIZON"]
        default:
            return explicitOperatorKeywords
        }
    }

    func matches(_ aircraft: Aircraft, mode: AirlineFilterMode) -> Bool {
        matchResult(for: aircraft, mode: mode).matches
    }

    func matchResult(for aircraft: Aircraft, mode: AirlineFilterMode) -> AirlineFilterMatch {
        guard self != .all else {
            return AirlineFilterMatch(
                matches: true,
                reason: "allCarriers",
                operatingCarrier: aircraft.operatorName ?? "unknown",
                callsignPrefix: callsignPrefix(for: aircraft)
            )
        }

        let operatorText = aircraft.operatorName?.uppercased() ?? ""
        let prefix = callsignPrefix(for: aircraft)
        let explicitCarrier = AirlineFilter.explicitCarrier(from: operatorText)

        if let explicitCarrier, explicitCarrier != self {
            return AirlineFilterMatch(
                matches: false,
                reason: "explicitOperatorIs\(explicitCarrier.rawValue)",
                operatingCarrier: aircraft.operatorName ?? "unknown",
                callsignPrefix: prefix
            )
        }

        if explicitOperatorKeywords.contains(where: { operatorText.contains($0) }) {
            return AirlineFilterMatch(
                matches: true,
                reason: "explicitOperator",
                operatingCarrier: aircraft.operatorName ?? "unknown",
                callsignPrefix: prefix
            )
        }

        if primaryCallsignPrefixes.contains(prefix) {
            return AirlineFilterMatch(
                matches: true,
                reason: "callsignPrefix",
                operatingCarrier: aircraft.operatorName ?? "unknown",
                callsignPrefix: prefix
            )
        }

        if mode == .includeCodeshares,
           codeshareOperatorKeywords.contains(where: { operatorText.contains($0) }) {
            return AirlineFilterMatch(
                matches: true,
                reason: "codeshareKeyword",
                operatingCarrier: aircraft.operatorName ?? "unknown",
                callsignPrefix: prefix
            )
        }

        return AirlineFilterMatch(
            matches: false,
            reason: "noCarrierMatch",
            operatingCarrier: aircraft.operatorName ?? "unknown",
            callsignPrefix: prefix
        )
    }

    private func callsignPrefix(for aircraft: Aircraft) -> String {
        let callsign = normalizedCallsign(aircraft.callsign) ?? ""
        return String(callsign.prefix { $0.isLetter })
    }

    private static func explicitCarrier(from operatorText: String) -> AirlineFilter? {
        guard !operatorText.isEmpty else { return nil }

        let orderedCarriers: [AirlineFilter] = [
            .american,
            .delta,
            .united,
            .southwest,
            .alaska,
            .jetBlue,
            .spirit,
            .frontier
        ]

        return orderedCarriers.first { carrier in
            carrier.explicitOperatorKeywords.contains { operatorText.contains($0) }
        }
    }
}

struct MapairplaneView: View {
    // Pauses while the map is off screen or the app is closed, and glides
    // planes between position updates.
    @StateObject private var dataFetcher = AircraftDataFetcher(pausesWithoutConsumers: true, animatesMotion: true)
    @StateObject private var airportSearch = AirportSearchService()
    @ObservedObject private var routeService = FlightRouteService.shared
    @ObservedObject private var historyService = FlightHistoryService.shared
    @State private var replayTarget: FlightReplayTarget?

    @AppStorage("showTrails") private var showTrails = true
    @AppStorage("mapStyle") private var mapStyle = "Standard"
    @AppStorage("showLiveAircraftBanner") private var showLiveAircraftBanner = false
    @AppStorage("tracker.selectedAirportCode") private var selectedAirportCode = "BGR"
    @AppStorage("tracker.selectedAirportName") private var selectedAirportName = "Bangor International Airport"
    @AppStorage("tracker.selectedAirportCity") private var selectedAirportCity = "Bangor"
    @AppStorage("tracker.selectedAirportState") private var selectedAirportState = "ME"
    @AppStorage("tracker.selectedAirportLatitude") private var selectedAirportLatitude = 44.8074
    @AppStorage("tracker.selectedAirportLongitude") private var selectedAirportLongitude = -68.8281
    @AppStorage("tracker.selectedAirlineFilter") private var selectedAirlineRawValue = AirlineFilter.american.rawValue
    @AppStorage("tracker.airlineFilterMode") private var airlineFilterModeRawValue = AirlineFilterMode.operatingCarrierOnly.rawValue
    @AppStorage("tracker.selectedAudience") private var selectedAudienceRawValue = AircraftAudience.traveler.rawValue
    /// 3D planes and a tilted map, like a flight simulator's outside view.
    @AppStorage("tracker.map3DEnabled") private var map3DEnabled = true
    /// Map filters: where the plane is (ground/low/high) and what kind it is.
    @AppStorage("tracker.mapAltitudeFilter") private var mapAltitudeFilterRawValue = AircraftAltitudeFilter.all.rawValue
    @AppStorage("tracker.mapKindFilter") private var mapKindFilterRawValue = AircraftKindFilter.all.rawValue
    // Extra map layers, switched from the "Layers" button.
    @AppStorage("mapLayers.radar") private var showRadarLayer = false
    @AppStorage("mapLayers.dayNight") private var showDayNightLayer = false
    @AppStorage("mapLayers.runways") private var showRunwaysLayer = false
    @AppStorage("mapLayers.airspace") private var showAirspaceLayer = false
    @StateObject private var radarStore = RadarTileStore()
    @StateObject private var radarCamera = RadarCameraTicker()
    @StateObject private var airportLayers = AirportLayersService()
    @State private var dayNightDate = Date()
    /// Runway numbers only show when zoomed in close enough to read them.
    @State private var isZoomedInForRunwayLabels = false
    /// Grid size for grouping planes when zoomed out (0 = show every plane).
    @State private var clusterCellDegrees: Double = 0
    /// Pins for every airport with nonstop service to/from BGR.
    @AppStorage("tracker.showRouteNetwork") private var showRouteNetwork = true

    @State private var cameraPosition: MapCameraPosition = .region(RadarAirport.bangor.defaultRegion)
    @State private var searchText = ""
    @State private var selectedAirport: RadarAirport = .bangor
    @State private var selectedAirline: AirlineFilter = .american
    @State private var selectedAircraftID: String?
    @State private var selectedAudience: AircraftAudience = .traveler
    @State private var showingSettingsSheet = false
    @State private var showingUpgradeSheet = false
    /// "Look Up": camera view that labels the planes in the sky.
    @State private var showingSkyView = false
    @State private var mapCameraHeadingDegrees: Double = 0
    @State private var mapCameraPitchDegrees: Double = 0
    /// Last camera center/distance, kept in a plain object so panning
    /// doesn't redraw the whole screen every frame.
    @State private var lastMapCamera = LastMapCamera()
    @State private var didRestorePreferences = false
    @State private var airlineFilterLogSignatures: [String: String] = [:]
    @State private var routeRoleLogSignatures: [String: String] = [:]
    @State private var planeIconDirectionLogSignatures: [String: String] = [:]
    @State private var lastLoggedMapCameraHeading: Int?
    /// Emergency banners the user closed (plane ID + code), so they stay closed.
    @State private var dismissedEmergencyKeys: Set<String> = []

    private var radarQueryRadiusNM: Double {
        selectedAirport.displayCode == "BGR" ? 150 : 120
    }

    private var radarFilterRadiusMeters: CLLocationDistance {
        radarQueryRadiusNM * 1852
    }

    private var currentAirlineFilterMode: AirlineFilterMode {
        AirlineFilterMode(rawValue: airlineFilterModeRawValue) ?? .operatingCarrierOnly
    }

    private var mapFilters: AircraftMapFilters {
        AircraftMapFilters(
            altitude: AircraftAltitudeFilter(rawValue: mapAltitudeFilterRawValue) ?? .all,
            kind: AircraftKindFilter(rawValue: mapKindFilterRawValue) ?? .all
        )
    }

    private var selectedAircraft: Aircraft? {
        guard let selectedAircraftID else { return nil }
        return dataFetcher.aircrafts.first { $0.icao24 == selectedAircraftID }
    }

    private var filteredAircrafts: [Aircraft] {
        let filters = mapFilters
        return dataFetcher.aircrafts.filter { aircraft in
            distance(from: aircraft.coordinate, to: selectedAirport.coordinate) <= radarFilterRadiusMeters &&
            // Planes in an emergency always show, whatever airline or filter is picked.
            (aircraft.emergencySquawk != nil ||
             (selectedAirline.matches(aircraft, mode: currentAirlineFilterMode) &&
              // The plane you tapped stays on the map even if it climbs or
              // lands out of the filter while you're following it.
              (aircraft.icao24 == selectedAircraftID || filters.matches(aircraft, airport: selectedAirport.coordinate))))
        }
    }

    /// Planes drawn on their own, plus count bubbles for planes bunched up on
    /// a zoomed-out map. The selected plane and emergencies are never grouped.
    private var groupedAircrafts: (planes: [Aircraft], clusters: [AircraftCluster]) {
        let selectedID = selectedAircraftID
        return AircraftClusterer.group(
            filteredAircrafts,
            cellDegrees: clusterCellDegrees,
            referenceLatitude: selectedAirport.coordinate.latitude,
            keepSeparate: { $0.icao24 == selectedID || $0.emergencySquawk != nil }
        )
    }

    /// Nearby planes squawking 7500/7600/7700 whose banner hasn't been closed,
    /// closest first.
    private var activeEmergencies: [(aircraft: Aircraft, squawk: EmergencySquawk)] {
        filteredAircrafts
            .compactMap { aircraft -> (aircraft: Aircraft, squawk: EmergencySquawk)? in
                guard let squawk = aircraft.emergencySquawk else { return nil }
                return (aircraft, squawk)
            }
            .filter { !dismissedEmergencyKeys.contains(emergencyKey($0.aircraft, $0.squawk)) }
            .sorted {
                distance(from: $0.aircraft.coordinate, to: selectedAirport.coordinate)
                < distance(from: $1.aircraft.coordinate, to: selectedAirport.coordinate)
            }
    }

    private func emergencyKey(_ aircraft: Aircraft, _ squawk: EmergencySquawk) -> String {
        "\(aircraft.icao24)-\(squawk.code)"
    }

    private var visibleAirports: [RadarAirport] {
        uniqueAirports([selectedAirport] + airportSearch.recentAirports + airportSearch.results.prefixArray(4))
    }

    /// BGR's route airports that don't already have a regular airport pin.
    private var routeNetworkAirports: [RouteNetworkAirport] {
        guard showRouteNetwork else { return [] }
        let pinned = Set(visibleAirports.map(\.id))
        return BGRRouteNetwork.airports.filter { !pinned.contains($0.code) }
    }

    private var selectedTrail: [CLLocationCoordinate2D] {
        guard let selectedAircraftID else { return [] }
        var trail = dataFetcher.trails[selectedAircraftID] ?? []

        if trail.isEmpty, let selectedAircraft {
            trail = [selectedAircraft.coordinate]
        }

        return trail
    }

    /// Altitude-colored pieces of the selected plane's flown path.
    private var selectedTrailSegments: [FlightTrailSegment] {
        guard let selectedAircraft, let selectedAircraftID else { return [] }
        var coordinates = dataFetcher.trails[selectedAircraftID] ?? []
        var altitudes = dataFetcher.trailAltitudes[selectedAircraftID] ?? []
        if altitudes.count != coordinates.count {
            altitudes = Array(repeating: nil, count: coordinates.count)
        }
        if let historyEnd = selectedHistoryEnd {
            coordinates.insert(historyEnd.coordinate, at: 0)
            altitudes.insert(historyEnd.altitudeMeters, at: 0)
        }
        return FlightTrail.segments(
            coordinates: coordinates,
            altitudesMeters: altitudes,
            currentPosition: selectedAircraft.coordinate,
            currentAltitudeMeters: selectedAircraft.altitude
        )
    }

    /// Live trail plus the plane's current spot, starting where the earlier
    /// history ends so the two read as one line.
    private var selectedLiveTrailCoordinates: [CLLocationCoordinate2D] {
        var coordinates = selectedTrail
        if let historyEnd = selectedHistoryEnd {
            coordinates.insert(historyEnd.coordinate, at: 0)
        }
        if let selectedAircraft {
            coordinates.append(selectedAircraft.coordinate)
        }
        return coordinates
    }

    /// Last point of the fetched history, if we have one.
    private var selectedHistoryEnd: (coordinate: CLLocationCoordinate2D, altitudeMeters: Double?)? {
        guard let history = historyService.history(for: selectedAircraftID),
              history.points.count > 1,
              let coordinate = history.coordinates.last else { return nil }
        return (coordinate, history.altitudesMeters.last ?? nil)
    }

    /// First point of the path we actually have (history, else live trail).
    private var selectedPathStart: CLLocationCoordinate2D? {
        if let history = historyService.history(for: selectedAircraftID),
           history.points.count > 1,
           let first = history.coordinates.first {
            return first
        }
        return selectedTrail.first
    }

    /// Airport the selected plane took off from: its route's origin, or the
    /// selected airport when it's clearly outbound from there.
    private func selectedDepartureAirportCoordinate(for aircraft: Aircraft) -> CLLocationCoordinate2D? {
        if let route = selectedRoute { return route.origin.coordinate }
        if directionRole(for: aircraft) == .outboundFromSelectedAirport { return selectedAirport.coordinate }
        return nil
    }

    /// Airport the selected plane is heading to: its route's destination, or
    /// the selected airport when it's clearly inbound there.
    private func selectedDestinationCoordinate(for aircraft: Aircraft) -> CLLocationCoordinate2D? {
        if let route = selectedRoute { return route.destination.coordinate }
        if directionRole(for: aircraft) == .inboundToSelectedAirport { return selectedAirport.coordinate }
        return nil
    }

    /// Origin and destination of the selected plane, when known and the
    /// plane is actually between them.
    private var selectedRoute: FlightRoute? {
        guard let aircraft = selectedAircraft,
              let route = routeService.route(for: aircraft.callsign, near: aircraft.coordinate) else { return nil }
        return route
    }

    private var searchAircraftMatches: [Aircraft] {
        let query = normalizedSearch(searchText)
        guard query.count >= 2 else { return [] }

        return Array(
            filteredAircrafts.filter { aircraft in
                let values = [
                    aircraft.callsign,
                    aircraft.registration,
                    aircraft.operatorName,
                    aircraft.typeCode,
                    aircraft.icao24
                ]

                return values.contains { value in
                    (value?.uppercased().contains(query) ?? false)
                }
            }
            .prefix(6)
        )
    }

    private var isShowingSearchResults: Bool {
        normalizedSearch(searchText).count >= 2 &&
        (!airportSearch.results.isEmpty || !searchAircraftMatches.isEmpty)
    }

    private var currentMapStyle: MapStyle {
        // Realistic elevation shows terrain and 3D buildings when tilted.
        let elevation: MapStyle.Elevation = map3DEnabled ? .realistic : .automatic
        switch mapStyle {
        case "Hybrid":
            return .hybrid(elevation: elevation)
        case "Satellite":
            return .imagery(elevation: elevation)
        default:
            return .standard(elevation: elevation)
        }
    }

    /// Map tilt used when 3D view is on, in degrees away from straight down.
    private static let tiltedMapPitch: Double = 55

    var body: some View {
        observingChanges(mainContent)
    }

    private var mainContent: some View {
        ZStack(alignment: .top) {
            MapReader { proxy in
                mapLayer
                    .coordinateSpace(.named(RadarOverlayView.coordinateSpaceName))
                    .overlay {
                        if showRadarLayer {
                            RadarOverlayView(proxy: proxy, camera: radarCamera, store: radarStore)
                                .ignoresSafeArea()
                        }
                    }
            }

            VStack(spacing: 10) {
                OfflineBanner(message: "You're offline. Planes will move again when you're back online.")

                searchPanel
                    .padding(.top, 10)
                    .padding(.horizontal)

                if let first = activeEmergencies.first {
                    EmergencyBanner(
                        aircraft: first.aircraft,
                        squawk: first.squawk,
                        othersCount: activeEmergencies.count - 1,
                        onShow: { selectedAircraftID = first.aircraft.icao24 },
                        onDismiss: {
                            dismissedEmergencyKeys.insert(emergencyKey(first.aircraft, first.squawk))
                        }
                    )
                    .padding(.horizontal)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if isShowingSearchResults {
                    searchResultsPanel
                        .padding(.horizontal)
                }

                airportChips
                    .padding(.horizontal)

                controlsPanel
                    .padding(.horizontal)

                if showLiveAircraftBanner {
                    radarStatusCard
                        .padding(.horizontal)
                }

                if let aircraft = selectedAircraft {
                    AircraftDetailView(
                        aircraft: aircraft,
                        airport: selectedAirport,
                        trail: selectedTrail,
                        routeStatus: routeStatus(for: aircraft),
                        audience: $selectedAudience,
                        onClose: { selectedAircraftID = nil },
                        onFocusPlane: { focus(on: aircraft, closeZoom: true) },
                        onFocusAirport: { focus(on: selectedAirport, closeZoom: true) }
                    )
                    .padding(.horizontal)

                    Button {
                        replayTarget = FlightReplayTarget(aircraft: aircraft, route: selectedRoute)
                    } label: {
                        Label("Replay flight", systemImage: "play.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.thinMaterial, in: Capsule())
                    }
                    .accessibilityHint("Plays back where this plane has flown, with altitude and speed graphs")
                }

                Spacer()

                if showRadarLayer {
                    RadarLegendView(store: radarStore)
                        .padding(.bottom, showTrails && selectedAircraft != nil ? 0 : 28)
                }

                if showTrails, selectedAircraft != nil {
                    FlightTrailLegend()
                        .padding(.bottom, 28)
                }
            }
        }
        .task(id: selectedAircraft?.callsign) {
            await routeService.load(callsign: selectedAircraft?.callsign, position: selectedAircraft?.coordinate)
        }
        .task(id: selectedAircraftID) {
            // Where the plane was before the app opened, drawn under the live trail.
            await historyService.load(icao24: selectedAircraftID)
        }
        .sheet(item: $replayTarget) { target in
            FlightReplayView(icao24: target.id, title: target.title, subtitle: target.subtitle)
                .paidFeature(.flightHistoryReplay) // free while the paid tier is off
        }
        .task(id: "\(showRunwaysLayer)-\(selectedAirport.id)") {
            guard showRunwaysLayer else { return }
            await airportLayers.loadRunways(around: selectedAirport.coordinate)
        }
        .task(id: "\(showAirspaceLayer)-\(selectedAirport.id)") {
            guard showAirspaceLayer else { return }
            await airportLayers.loadAirspace(around: selectedAirport.coordinate)
        }
        .task(id: showDayNightLayer) {
            // Move the day/night line along every few minutes.
            while showDayNightLayer && !Task.isCancelled {
                dayNightDate = Date()
                try? await Task.sleep(for: .seconds(300))
            }
        }
        .navigationTitle("Aircraft Tracker")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingSettingsSheet) {
            TrackerSettingsView {
                showingSettingsSheet = false
                showingUpgradeSheet = true
            }
        }
        .sheet(isPresented: $showingUpgradeSheet) {
            UpgradeView()
        }
        .fullScreenCover(isPresented: $showingSkyView) {
            SkyLookUpView()
        }
    }

    /// Saves preferences and reacts to changes. Kept apart from `body` so the
    /// compiler checks two shorter modifier chains instead of one very long one.
    private func observingChanges<Content: View>(_ content: Content) -> some View {
        content
            .onAppear {
                dataFetcher.beginUpdates()
                restoreTrackerPreferencesIfNeeded()
                syncAirport(force: true)
                logBannerVisibility(showLiveAircraftBanner)
                logMapPreferenceSummary()
                logAirlineFilterAudit()
            }
            .onDisappear {
                // Stop downloading positions while another screen covers the map.
                dataFetcher.endUpdates()
            }
            .onChange(of: showTrails) { _, newValue in
                print("[Preferences] saved showTrails=\(newValue)")
            }
            .onChange(of: mapStyle) { _, newValue in
                print("[Preferences] saved mapStyle=\(newValue)")
            }
            .onChange(of: showLiveAircraftBanner) { _, newValue in
                logBannerVisibility(newValue)
                print("[Preferences] saved showLiveAircraftBanner=\(newValue)")
            }
            .onChange(of: searchText) { _, newValue in
                airportSearch.updateSearch(for: newValue)
            }
            .onChange(of: selectedAirport.id) { _, _ in
                saveSelectedAirport(selectedAirport)
                syncAirport(force: true)
                logAirlineFilterAudit()
                if let selectedAircraft {
                    logRouteRoleIfNeeded(selectedAircraft)
                }
            }
            .onChange(of: selectedAirline) { _, _ in
                selectedAirlineRawValue = selectedAirline.rawValue
                print("[Preferences] saved selectedAirlineFilter=\(selectedAirline.rawValue)")
                logAirlineFilterAudit()
                guard let selectedAircraft, !selectedAirline.matches(selectedAircraft, mode: currentAirlineFilterMode) else { return }
                selectedAircraftID = nil
            }
            .onChange(of: airlineFilterModeRawValue) { _, newValue in
                print("[Preferences] saved airlineFilterMode=\(newValue)")
                logAirlineFilterAudit()
                guard let selectedAircraft, !selectedAirline.matches(selectedAircraft, mode: currentAirlineFilterMode) else { return }
                selectedAircraftID = nil
            }
            .onChange(of: mapAltitudeFilterRawValue) { _, newValue in
                print("[Preferences] saved mapAltitudeFilter=\(newValue)")
                deselectAircraftHiddenByMapFilters()
            }
            .onChange(of: mapKindFilterRawValue) { _, newValue in
                print("[Preferences] saved mapKindFilter=\(newValue)")
                deselectAircraftHiddenByMapFilters()
            }
            .onChange(of: selectedAudience) { _, newValue in
                selectedAudienceRawValue = newValue.rawValue
                print("[Preferences] saved selectedAudience=\(newValue.rawValue)")
            }
            .onChange(of: selectedAircraftID) { _, _ in
                guard let aircraft = selectedAircraft else { return }
                focus(on: aircraft, closeZoom: true)
                logPlaneIconDirectionIfNeeded(aircraft)
                logRouteRoleIfNeeded(aircraft)
            }
            .onChange(of: dataFetcher.aircrafts) { _, updatedAircraft in
                logAirlineFilterAudit()
                guard let selectedAircraftID else { return }
                if updatedAircraft.contains(where: { $0.icao24 == selectedAircraftID }) == false {
                    self.selectedAircraftID = nil
                } else if let aircraft = selectedAircraft {
                    logPlaneIconDirectionIfNeeded(aircraft)
                    logRouteRoleIfNeeded(aircraft)
                }
            }
    }

    private var mapLayer: some View {
        let grouped = groupedAircrafts
        return Map(position: $cameraPosition) {
            if showDayNightLayer {
                ForEach(Array(DayNightShade.nightPolygons(at: dayNightDate).enumerated()), id: \.offset) { _, polygon in
                    MapPolygon(coordinates: polygon)
                        .foregroundStyle(Color.black.opacity(0.22))
                }
            }

            if showAirspaceLayer {
                ForEach(airportLayers.airspace) { shape in
                    MapPolygon(coordinates: shape.outline)
                        .foregroundStyle(shape.color.opacity(0.06))
                        .stroke(
                            shape.color.opacity(0.8),
                            style: StrokeStyle(lineWidth: shape.airspaceClass == "D" ? 1.5 : 2, dash: shape.airspaceClass == "D" ? [6, 4] : [])
                        )
                }
            }

            if showRunwaysLayer {
                ForEach(airportLayers.runways) { runway in
                    MapPolygon(coordinates: runway.outline)
                        .foregroundStyle(Color(white: 0.25).opacity(0.85))
                        .stroke(Color.white.opacity(0.9), lineWidth: 1)
                }

                if isZoomedInForRunwayLabels {
                    ForEach(airportLayers.runways) { runway in
                        ForEach(Array(runway.endLabels.enumerated()), id: \.offset) { _, end in
                            Annotation("", coordinate: end.coordinate, anchor: .center) {
                                Text(end.text)
                                    .font(.caption2.weight(.heavy).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                                    .accessibilityLabel("Runway \(end.text)")
                            }
                            .annotationTitles(.hidden)
                        }
                    }
                }
            }

            if showTrails, let aircraft = selectedAircraft {
                // Behind the plane: a faint dotted line from the airport it left
                // to the start of the path we actually have, so the flown path
                // never floats in mid-air.
                if let start = selectedDepartureAirportCoordinate(for: aircraft) {
                    MapPolyline(
                        coordinates: [start, selectedPathStart ?? aircraft.coordinate],
                        contourStyle: .geodesic
                    )
                    .stroke(
                        Color.gray.opacity(0.75),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6])
                    )
                }

                // Ahead of the plane: where it's going.
                if let destination = selectedDestinationCoordinate(for: aircraft) {
                    MapPolyline(
                        coordinates: [aircraft.coordinate, destination],
                        contourStyle: .geodesic
                    )
                    .stroke(
                        Color.orange.opacity(0.9),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [8, 6])
                    )
                }

                if let route = selectedRoute {
                    ForEach(routeAirportsToPin(route)) { pin in
                        Annotation(pin.airport.name, coordinate: pin.airport.coordinate) {
                            routeAirportPin(pin)
                        }
                    }
                }
            }

            if showTrails, let history = historyService.history(for: selectedAircraftID), history.points.count > 1 {
                // Earlier part of this flight, from before the app was watching.
                ForEach(FlightTrail.segments(
                    coordinates: history.coordinates,
                    altitudesMeters: history.altitudesMeters,
                    currentPosition: nil,
                    currentAltitudeMeters: nil
                )) { segment in
                    MapPolyline(coordinates: segment.coordinates)
                        .stroke(
                            segment.color.opacity(0.7),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                        )
                }
            }

            if showTrails, selectedTrail.count > 1 || selectedHistoryEnd != nil {
                // The path flown while the app watched, joined onto the earlier
                // history: every turn and circle stays behind the plane like
                // footprints in snow. A soft white band sits under it.
                MapPolyline(coordinates: selectedLiveTrailCoordinates)
                    .stroke(
                        Color.white.opacity(0.55),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round)
                    )

                ForEach(selectedTrailSegments) { segment in
                    MapPolyline(coordinates: segment.coordinates)
                        .stroke(
                            segment.color,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                        )
                }
            }

            // Faint lines from BGR to every airport it has flights to, like
            // the route maps in other flight apps. Hidden while a plane is
            // selected so its own route stands out.
            if showRouteNetwork, selectedAircraft == nil {
                ForEach(BGRRouteNetwork.airports) { airport in
                    MapPolyline(coordinates: [RadarAirport.bangor.coordinate, airport.coordinate], contourStyle: .geodesic)
                        .stroke(.blue.opacity(0.22), style: StrokeStyle(lineWidth: 1.2, dash: [6, 6]))
                }
            }

            ForEach(routeNetworkAirports) { airport in
                Annotation(airport.name, coordinate: airport.coordinate, anchor: .center) {
                    routeNetworkPin(for: airport)
                }
                .annotationTitles(.hidden)
            }

            ForEach(visibleAirports) { airport in
                Annotation(airport.displayName, coordinate: airport.coordinate) {
                    airportPin(for: airport)
                }
            }

            ForEach(grouped.clusters) { cluster in
                Annotation("", coordinate: cluster.coordinate, anchor: .center) {
                    Button {
                        zoom(into: cluster)
                    } label: {
                        AircraftClusterBadge(count: cluster.count)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(cluster.count) planes")
                    .accessibilityHint("Zooms in to show each plane")
                }
                .annotationTitles(.hidden)
            }

            ForEach(grouped.planes) { aircraft in
                Annotation(aircraft.callsign ?? aircraft.icao24, coordinate: aircraft.coordinate) {
                    aircraftButton(for: aircraft)
                }
            }
        }
        .mapStyle(currentMapStyle)
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .continuous) { context in
            if showRadarLayer {
                radarCamera.center = context.camera.centerCoordinate
                radarCamera.distance = context.camera.distance
            }
            let zoomedIn = context.camera.distance < 25_000
            if zoomedIn != isZoomedInForRunwayLabels {
                isZoomedInForRunwayLabels = zoomedIn
            }
            // Only redraw the planes when the map turns by a whole degree;
            // setting this on every frame redrew the whole map while panning.
            let heading = context.camera.heading
            if abs(AircraftMotionSmoother.shortestAngleDelta(from: mapCameraHeadingDegrees, to: heading)) >= 1 {
                mapCameraHeadingDegrees = heading
            }
            let cellDegrees = AircraftClusterer.cellDegrees(forVisibleLatitudeSpan: context.region.span.latitudeDelta)
            if cellDegrees != clusterCellDegrees {
                clusterCellDegrees = cellDegrees
            }
            // 3D plane pictures change in 5° steps; only redraw on a new step.
            let roundedPitch = (context.camera.pitch / 5).rounded() * 5
            if roundedPitch != mapCameraPitchDegrees {
                mapCameraPitchDegrees = roundedPitch
            }
            lastMapCamera.center = context.camera.centerCoordinate
            lastMapCamera.distance = context.camera.distance
            let roundedCameraHeading = Int(round(mapCameraHeadingDegrees))
            if abs(mapCameraHeadingDegrees) > 1,
               lastLoggedMapCameraHeading != roundedCameraHeading {
                lastLoggedMapCameraHeading = roundedCameraHeading
                print("[PlaneIconDirection] mapCameraHeading=\(roundedCameraHeading) applying camera compensation")
            }
            if let selectedAircraft {
                logPlaneIconDirectionIfNeeded(selectedAircraft)
            }
        }
        .onChange(of: showRadarLayer) { _, isOn in
            guard isOn else { return }
            // Start the radar where the map is now, not where it was last time.
            radarCamera.center = lastMapCamera.center
            radarCamera.distance = lastMapCamera.distance
        }
        .ignoresSafeArea()
    }

    private var searchPanel: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Search airport, callsign, tail, or ICAO", text: $searchText)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    airportSearch.clearResults()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 12, x: 0, y: 6)
    }

    private var searchResultsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !airportSearch.results.isEmpty {
                Text("Airports")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(airportSearch.results.prefixArray(5)) { airport in
                    Button {
                        selectAirport(airport)
                    } label: {
                        HStack {
                            Image(systemName: "mappin.and.ellipse")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(airport.displayName)
                                Text(airport.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if !searchAircraftMatches.isEmpty {
                Text("Aircraft")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(searchAircraftMatches) { aircraft in
                    Button {
                        selectedAircraftID = aircraft.icao24
                        searchText = ""
                        airportSearch.clearResults()
                    } label: {
                        HStack {
                            PlaceholderAircraftMarkerView(
                                headingDegrees: aircraft.displayHeading ?? 0,
                                mapHeadingDegrees: 0,
                                isSelected: false,
                                airline: aircraft.callsign
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased())
                                Text(aircraft.operatorName ?? aircraft.typeDescription ?? aircraft.source)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 12, x: 0, y: 6)
    }

    private var airportChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(airportSearch.recentAirports.prefixArray(8)) { airport in
                    Button {
                        selectAirport(airport)
                    } label: {
                        Label(airport.displayCode, systemImage: airport.id == selectedAirport.id ? "mappin.circle.fill" : "mappin.circle")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                airport.id == selectedAirport.id
                                ? Color.blue.opacity(0.18)
                                : Color.white.opacity(0.74),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var controlsPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(AirlineFilter.allCases) { filter in
                        Button {
                            selectedAirline = filter
                        } label: {
                            if filter == selectedAirline {
                                Label(filter.menuLabel, systemImage: "checkmark")
                            } else {
                                Text(filter.menuLabel)
                            }
                        }
                    }
                } label: {
                    TrackerChip(icon: "line.3.horizontal.decrease.circle", text: selectedAirline.rawValue)
                }

                mapFiltersMenu

                MapLayersMenu()

                Button {
                    focus(on: selectedAirport, closeZoom: true)
                } label: {
                    TrackerChip(icon: "mappin.and.ellipse", text: "Airport")
                }
                .buttonStyle(.plain)

                Button {
                    guard let aircraft = selectedAircraft else { return }
                    focus(on: aircraft, closeZoom: true)
                } label: {
                    TrackerChip(icon: "scope", text: "Plane")
                }
                .buttonStyle(.plain)
                .disabled(selectedAircraft == nil)

                Button {
                    focus(on: selectedAirport, closeZoom: false)
                } label: {
                    TrackerChip(icon: "plus.magnifyingglass", text: "Wide")
                }
                .buttonStyle(.plain)

                Button {
                    showRouteNetwork.toggle()
                } label: {
                    TrackerChip(icon: showRouteNetwork ? "point.3.filled.connected.trianglepath.dotted" : "point.3.connected.trianglepath.dotted", text: "Routes")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showRouteNetwork ? "Hide BGR route airports" : "Show BGR route airports")

                Button {
                    toggleMap3D()
                } label: {
                    TrackerChip(icon: map3DEnabled ? "view.3d" : "view.2d", text: map3DEnabled ? "3D" : "2D")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(map3DEnabled ? "3D view on. Switch to flat map" : "Flat map. Switch to 3D view")

                Button {
                    showingSkyView = true
                } label: {
                    TrackerChip(icon: "camera.viewfinder", text: "Look Up")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Look up: point your camera at the sky to name the planes")

                Button {
                    showingUpgradeSheet = true
                } label: {
                    TrackerChip(icon: "sparkles", text: "Pro")
                }
                .buttonStyle(.plain)

                Button {
                    showingSettingsSheet = true
                } label: {
                    TrackerChip(icon: "gearshape.fill", text: "Settings")
                }
                .buttonStyle(.plain)

                Button {
                    dataFetcher.fetchNow()
                } label: {
                    TrackerStatusChip(
                        icon: "arrow.clockwise",
                        text: "Refresh",
                        color: trackerHealthColor
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// One chip with two short lists: where the planes are, and what kind.
    /// Picking the checked option again does nothing; "Show all planes"
    /// clears both.
    private var mapFiltersMenu: some View {
        let filters = mapFilters
        return Menu {
            Section("Where") {
                ForEach(AircraftAltitudeFilter.allCases) { option in
                    Button {
                        mapAltitudeFilterRawValue = option.rawValue
                    } label: {
                        Label(option.title, systemImage: option == filters.altitude ? "checkmark" : option.systemImage)
                    }
                }
            }

            Section("Type of plane") {
                ForEach(AircraftKindFilter.allCases) { option in
                    Button {
                        mapKindFilterRawValue = option.rawValue
                    } label: {
                        Label(option.title, systemImage: option == filters.kind ? "checkmark" : option.systemImage)
                    }
                }
            }

            if !filters.isDefault {
                Section {
                    Button(role: .destructive) {
                        mapAltitudeFilterRawValue = AircraftAltitudeFilter.all.rawValue
                        mapKindFilterRawValue = AircraftKindFilter.all.rawValue
                    } label: {
                        Label("Show all planes", systemImage: "arrow.counterclockwise")
                    }
                }
            }
        } label: {
            TrackerChip(
                icon: "slider.horizontal.3",
                text: filters.chipText
            )
            .overlay(
                Capsule()
                    .stroke(Color.blue.opacity(filters.isDefault ? 0 : 0.7), lineWidth: 1.5)
            )
        }
        .accessibilityLabel(filters.isDefault ? "Map filters. Showing all planes" : "Map filters. Showing \(filters.chipText)")
    }

    private func deselectAircraftHiddenByMapFilters() {
        guard let selectedAircraft,
              !mapFilters.matches(selectedAircraft, airport: selectedAirport.coordinate) else { return }
        selectedAircraftID = nil
    }

    private var trackerHealthColor: Color {
        if dataFetcher.lastSource == "Unavailable" {
            return .red
        }

        if let error = dataFetcher.lastError, error.isEmpty == false {
            return .yellow
        }

        return .green
    }

    private var radarStatusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(filteredAircrafts.count) live aircraft")
                    .font(.caption.weight(.semibold))

                Text("within \(Int(radarQueryRadiusNM))nm of \(selectedAirport.displayCode)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                if let lastRefresh = dataFetcher.lastRefresh {
                    Text(lastRefresh.formatted(date: .omitted, time: .shortened))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Button {
                    dataFetcher.fetchNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh live aircraft")
            }

            Text(dataFetcher.lastSource)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            // Remind people a filter is hiding planes, with a one-tap way out,
            // so an empty-looking map never feels broken.
            if !mapFilters.isDefault {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text("Showing only: \(mapFilters.chipText)")
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Show all") {
                        mapAltitudeFilterRawValue = AircraftAltitudeFilter.all.rawValue
                        mapKindFilterRawValue = AircraftKindFilter.all.rawValue
                    }
                    .font(.caption2.weight(.semibold))
                }
                .font(.caption2)
                .foregroundStyle(.blue)
            }

            if let error = dataFetcher.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(3)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 12, x: 0, y: 6)
    }

    private func airportPin(for airport: RadarAirport) -> some View {
        Button {
            selectAirport(airport)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: airport.id == selectedAirport.id ? "mappin.circle.fill" : "mappin.circle")
                    .font(.title2)
                    .foregroundStyle(airport.id == selectedAirport.id ? .blue : .red)

                Text(airport.displayCode)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    /// Small pin for an airport BGR flies to. Tapping it moves the live map
    /// there, so you can watch an inbound plane at its origin gate and taxi out.
    private func routeNetworkPin(for airport: RouteNetworkAirport) -> some View {
        Button {
            selectAirport(airport.radarAirport)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "airplane.circle.fill")
                    .font(.body)
                    .foregroundStyle(.white, .blue)
                Text(airport.code)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(airport.code), \(airport.name). \(airport.airlineSummary)")
        .accessibilityHint("Shows live planes at this airport")
    }

    private func aircraftButton(for aircraft: Aircraft) -> some View {
        let isSelected = selectedAircraftID == aircraft.icao24
        let phase = AircraftMapPhase.resolve(for: aircraft, airport: selectedAirport.coordinate)

        return Button {
            let willSelect = selectedAircraftID != aircraft.icao24
            selectedAircraftID = willSelect ? aircraft.icao24 : nil
            logAircraftTap(aircraft, selected: willSelect)
        } label: {
            AircraftMapMarkerView(
                aircraft: aircraft,
                phase: phase,
                mapHeadingDegrees: mapCameraHeadingDegrees,
                mapPitchDegrees: mapCameraPitchDegrees,
                isSelected: isSelected,
                prefers3D: shouldUse3DMarker(for: aircraft),
                routeText: isSelected ? selectedRoute?.label : nil
            )
        }
        .buttonStyle(.plain)
        .background {
            if let squawk = aircraft.emergencySquawk {
                EmergencyPulseRing(squawk: squawk)
            }
        }
        .overlay(alignment: .top) {
            if let squawk = aircraft.emergencySquawk {
                EmergencyCodeTag(squawk: squawk)
                    .offset(y: -14)
            }
        }
        // Higher planes draw over lower ones, the way they'd overlap in 3D;
        // planes in an emergency draw over everything but the selected one.
        .zIndex(isSelected ? 100_000 : (aircraft.emergencySquawk != nil ? 90_000 : (aircraft.altitude ?? 0) / 10))
    }

    private struct RouteAirportPin: Identifiable {
        let airport: FlightRouteAirport
        let isOrigin: Bool
        var id: String { "\(isOrigin ? "from" : "to")-\(airport.code)" }
    }

    /// Origin and destination pins, skipping the airport already pinned.
    private func routeAirportsToPin(_ route: FlightRoute) -> [RouteAirportPin] {
        let pinnedCodes = Set(visibleAirports.map { $0.displayCode.uppercased() })
        return [
            RouteAirportPin(airport: route.origin, isOrigin: true),
            RouteAirportPin(airport: route.destination, isOrigin: false)
        ]
        .filter { !pinnedCodes.contains($0.airport.code.uppercased()) }
    }

    private func routeAirportPin(_ pin: RouteAirportPin) -> some View {
        VStack(spacing: 3) {
            Image(systemName: pin.isOrigin ? "airplane.departure" : "airplane.arrival")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(pin.isOrigin ? Color.gray : Color.black.opacity(0.75), in: Circle())

            Text(pin.airport.code)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.regularMaterial, in: Capsule())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pin.isOrigin ? "From" : "To") \(pin.airport.name)")
    }

    private func shouldUse3DMarker(for aircraft: Aircraft) -> Bool {
        map3DEnabled && AircraftSpriteRenderer.shared.isAvailable
    }

    private func toggleMap3D() {
        map3DEnabled.toggle()
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .camera(
                MapCamera(
                    centerCoordinate: lastMapCamera.center,
                    distance: lastMapCamera.distance,
                    heading: mapCameraHeadingDegrees,
                    pitch: map3DEnabled ? Self.tiltedMapPitch : 0
                )
            )
        }
    }

    /// Moves the map to a spot. In 3D view keeps the tilt and rotation
    /// instead of snapping back to a flat, north-up map.
    private func moveCamera(to center: CLLocationCoordinate2D, span: MKCoordinateSpan) {
        withAnimation(.easeInOut(duration: 0.25)) {
            if map3DEnabled {
                cameraPosition = .camera(
                    MapCamera(
                        centerCoordinate: center,
                        distance: span.latitudeDelta * 111_000 * 1.6,
                        heading: mapCameraHeadingDegrees,
                        pitch: Self.tiltedMapPitch
                    )
                )
            } else {
                cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
            }
        }
    }

    /// Tapping a cluster zooms in on it until its planes split apart.
    private func zoom(into cluster: AircraftCluster) {
        let currentSpan = max(clusterCellDegrees * 12, 0.5)
        let span = MKCoordinateSpan(latitudeDelta: currentSpan / 4, longitudeDelta: currentSpan / 4)
        moveCamera(to: cluster.coordinate, span: span)
    }

    private func logAircraftTap(_ aircraft: Aircraft, selected: Bool) {
        let callsign = aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
        let type = aircraft.typeCode ?? aircraft.typeDescription ?? "unknown"
        let source = shouldUse3DMarker(for: aircraft) ? "customModel" : "standard"
        let cardMode = selected ? "compact" : "hidden"
        print("[AircraftTap] tapped=\(callsign) type=\(type) source=\(source) selected=\(selected) card=\(cardMode)")

        if selected {
            logPlaneIconDirectionIfNeeded(aircraft)
        }
    }

    private func logPlaneIconDirectionIfNeeded(_ aircraft: Aircraft) {
        guard let rawHeading = aircraft.displayHeading else { return }

        let calibration = aircraft.renderAsset?.visualCalibration ?? .default2D
        let visualKind = aircraft.renderAsset == nil ? "defaultIcon" : "customModel"
        let finalRotation = AircraftVisualCalibrationStore.displayRotationDegrees(
            headingDegrees: rawHeading,
            calibration: calibration,
            mapCameraHeadingDegrees: mapCameraHeadingDegrees
        )
        let callsign = aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
        let movement = aircraft.movementBearingDegrees
        let movementText = movement.map { "\(Int(round($0)))" } ?? "unknown"
        let delta = movement.map {
            abs(AircraftHeadingResolver.shortestAngleDelta(from: $0, to: rawHeading))
        }
        let signature = [
            callsign,
            visualKind,
            "\(Int(round(rawHeading)))",
            aircraft.headingSource.rawValue,
            "\(Int(round(calibration.noseDirectionAtZeroDegrees)))",
            "\(Int(round(mapCameraHeadingDegrees)))",
            "\(Int(round(finalRotation)))",
            movementText
        ].joined(separator: "|")

        guard planeIconDirectionLogSignatures[aircraft.icao24] != signature else { return }
        planeIconDirectionLogSignatures[aircraft.icao24] = signature

        print("[PlaneIconDirection] flight=\(callsign) type=\(visualKind) rawHeading=\(Int(round(rawHeading))) source=\(aircraft.headingSource.rawValue) iconZeroNose=\(Int(round(calibration.noseDirectionAtZeroDegrees))) mapCamera=\(Int(round(mapCameraHeadingDegrees))) finalRotation=\(Int(round(finalRotation))) movementBearing=\(movementText)")

        if let delta, delta > 45 {
            print("[PlaneIconDirection BUG] flight=\(callsign) \(visualKind) appears off from movement line. Check DEFAULT_AIRPLANE_ICON noseDirectionAtZeroDegrees. movement=\(movementText) visual=\(Int(round(rawHeading))) delta=\(Int(round(delta)))")
        }
    }

    private func logBannerVisibility(_ isVisible: Bool) {
        print("[MapUI] showLiveAircraftBanner=\(isVisible) bannerHidden=\(!isVisible)")
    }

    private func logMapPreferenceSummary() {
        print("[Preferences] restored airport=\(selectedAirport.displayCode) airline=\(selectedAirline.rawValue) mode=\(currentAirlineFilterMode.rawValue) banner=\(showLiveAircraftBanner) mapStyle=\(mapStyle) trails=\(showTrails)")
    }

    private func restoreTrackerPreferencesIfNeeded() {
        guard !didRestorePreferences else { return }
        didRestorePreferences = true

        selectedAirport = restoredAirport()
        selectedAirline = AirlineFilter(rawValue: selectedAirlineRawValue) ?? .american
        selectedAudience = AircraftAudience(rawValue: selectedAudienceRawValue) ?? .traveler
        airportSearch.select(selectedAirport)
        print("[Preferences] restored selectedAirportCode=\(selectedAirport.displayCode)")
        print("[Preferences] restored selectedAirlineFilter=\(selectedAirline.rawValue)")
        print("[Preferences] restored selectedAudience=\(selectedAudience.rawValue)")
    }

    private func restoredAirport() -> RadarAirport {
        let code = selectedAirportCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        if let seedAirport = RadarAirport.seedAirports.first(where: { $0.displayCode == code }) {
            return seedAirport
        }

        guard selectedAirportLatitude.isFinite,
              selectedAirportLongitude.isFinite,
              abs(selectedAirportLatitude) <= 90,
              abs(selectedAirportLongitude) <= 180 else {
            return .bangor
        }

        return RadarAirport(
            code: code.isEmpty ? "BGR" : code,
            name: selectedAirportName.isEmpty ? (code.isEmpty ? "Bangor International Airport" : code) : selectedAirportName,
            city: selectedAirportCity,
            state: selectedAirportState,
            latitude: selectedAirportLatitude,
            longitude: selectedAirportLongitude
        )
    }

    private func saveSelectedAirport(_ airport: RadarAirport) {
        selectedAirportCode = airport.displayCode
        selectedAirportName = airport.name
        selectedAirportCity = airport.city
        selectedAirportState = airport.state
        selectedAirportLatitude = airport.latitude
        selectedAirportLongitude = airport.longitude
        print("[Preferences] saved selectedAirportCode=\(airport.displayCode)")
    }

    private func logAirlineFilterAudit() {
        let mode = currentAirlineFilterMode

        for aircraft in dataFetcher.aircrafts {
            let match = selectedAirline.matchResult(for: aircraft, mode: mode)
            let callsign = aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
            let signature = [
                selectedAirline.rawValue,
                mode.rawValue,
                match.matches.description,
                match.reason,
                match.operatingCarrier,
                match.callsignPrefix
            ].joined(separator: "|")

            guard airlineFilterLogSignatures[aircraft.icao24] != signature else { continue }
            airlineFilterLogSignatures[aircraft.icao24] = signature

            print("[AirlineFilter] selected=\(selectedAirline.rawValue) mode=\(mode.rawValue) flight=\(callsign) operating=\(match.operatingCarrier) callsignPrefix=\(match.callsignPrefix.isEmpty ? "unknown" : match.callsignPrefix) match=\(match.matches) reason=\(match.reason)")
        }
    }

    private func syncAirport(force: Bool) {
        let changed = dataFetcher.updateQuery(center: selectedAirport.coordinate, radiusNM: radarQueryRadiusNM)

        if force {
            focus(on: selectedAirport, closeZoom: false)
        } else if !changed {
            dataFetcher.fetchNow()
        }
    }

    private func selectAirport(_ airport: RadarAirport) {
        selectedAirport = airport
        selectedAircraftID = nil
        searchText = ""
        airportSearch.select(airport)
    }

    private func focus(on airport: RadarAirport, closeZoom: Bool) {
        let span = closeZoom
        ? MKCoordinateSpan(latitudeDelta: 1.3, longitudeDelta: 1.3)
        : MKCoordinateSpan(latitudeDelta: 3.1, longitudeDelta: 3.1)

        moveCamera(to: airport.coordinate, span: span)
    }

    private func focus(on aircraft: Aircraft, closeZoom: Bool) {
        let span = closeZoom
        ? MKCoordinateSpan(latitudeDelta: 0.7, longitudeDelta: 0.7)
        : MKCoordinateSpan(latitudeDelta: 1.6, longitudeDelta: 1.6)

        moveCamera(to: aircraft.coordinate, span: span)
    }

    private func routeStatus(for aircraft: Aircraft) -> String {
        let currentDistanceNM = (aircraft.distanceNauticalMiles
                                 ?? distance(from: aircraft.coordinate, to: selectedAirport.coordinate) / 1852)

        switch directionRole(for: aircraft) {
        case .localNearSelectedAirport:
            return "Live near \(selectedAirport.displayCode) • \(String(format: "%.1f", currentDistanceNM))nm out"
        case .inboundToSelectedAirport:
            return "Inbound to \(selectedAirport.displayCode) • \(String(format: "%.1f", currentDistanceNM))nm out"
        case .outboundFromSelectedAirport:
            return "Outbound from \(selectedAirport.displayCode) • \(String(format: "%.1f", currentDistanceNM))nm away"
        case .unknown:
            if let trend = distanceTrendNM(for: aircraft), abs(trend) < 0.3, (aircraft.speedKnots ?? 0) > 40 {
                return "Holding near \(selectedAirport.displayCode)"
            }

            return "Live near \(selectedAirport.displayCode) • \(String(format: "%.1f", currentDistanceNM))nm out"
        }
    }

    private func directionRole(for aircraft: Aircraft) -> FlightDirectionRole {
        let currentDistanceNM = distance(from: aircraft.coordinate, to: selectedAirport.coordinate) / 1852
        let speedKnots = aircraft.speedKnots ?? 0

        if currentDistanceNM <= 1.5 && speedKnots <= 45 {
            return .localNearSelectedAirport
        }

        if let trend = distanceTrendNM(for: aircraft) {
            if trend <= -0.35 {
                return .inboundToSelectedAirport
            }

            if trend >= 0.35 {
                return .outboundFromSelectedAirport
            }
        }

        if let heading = aircraft.displayHeading {
            let outboundBearing = AircraftHeadingResolver.bearingDegrees(
                from: selectedAirport.coordinate,
                to: aircraft.coordinate
            )
            let inboundBearing = AircraftHeadingResolver.bearingDegrees(
                from: aircraft.coordinate,
                to: selectedAirport.coordinate
            )
            let outboundDelta = abs(AircraftHeadingResolver.shortestAngleDelta(from: outboundBearing, to: heading))
            let inboundDelta = abs(AircraftHeadingResolver.shortestAngleDelta(from: inboundBearing, to: heading))

            if outboundDelta <= 70 {
                return .outboundFromSelectedAirport
            }

            if inboundDelta <= 70 {
                return .inboundToSelectedAirport
            }
        }

        if currentDistanceNM <= 3 {
            return .localNearSelectedAirport
        }

        return .unknown
    }

    private func distanceTrendNM(for aircraft: Aircraft) -> Double? {
        let trail = dataFetcher.trails[aircraft.icao24] ?? []
        guard trail.count > 1 else { return nil }

        let currentDistanceNM = distance(from: aircraft.coordinate, to: selectedAirport.coordinate) / 1852
        let currentCoordinate = aircraft.coordinate
        let previous = trail.dropLast().last { coordinate in
            distance(from: coordinate, to: currentCoordinate) > 30
        } ?? trail.first

        guard let previous else { return nil }
        let previousDistanceNM = distance(from: previous, to: selectedAirport.coordinate) / 1852
        return currentDistanceNM - previousDistanceNM
    }

    private func logRouteRoleIfNeeded(_ aircraft: Aircraft) {
        let role = directionRole(for: aircraft)
        let callsign = aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
        let target: String

        switch role {
        case .inboundToSelectedAirport:
            target = selectedAirport.displayCode
        case .outboundFromSelectedAirport:
            target = "forwardAwayFrom\(selectedAirport.displayCode)"
        case .localNearSelectedAirport:
            target = "currentMovementOnly"
        case .unknown:
            target = "none"
        }

        let signature = [
            selectedAirport.displayCode,
            role.rawValue,
            target,
            aircraft.displayHeading.map { "\(Int(round($0)))" } ?? "unknown",
            aircraft.speedKnots.map { "\(Int(round($0)))" } ?? "unknown"
        ].joined(separator: "|")

        guard routeRoleLogSignatures[aircraft.icao24] != signature else { return }
        routeRoleLogSignatures[aircraft.icao24] = signature
        print("[RouteRole] flight=\(callsign) role=\(role.rawValue) selectedAirport=\(selectedAirport.displayCode)")
        print("[RouteTarget] flight=\(callsign) role=\(role.rawValue) target=\(target)")
    }

    private func coordinate(from coordinate: CLLocationCoordinate2D,
                            bearingDegrees: Double,
                            distanceMeters: CLLocationDistance) -> CLLocationCoordinate2D {
        let earthRadiusMeters = 6_371_000.0
        let bearing = bearingDegrees * .pi / 180
        let angularDistance = distanceMeters / earthRadiusMeters
        let latitude = coordinate.latitude * .pi / 180
        let longitude = coordinate.longitude * .pi / 180

        let destinationLatitude = asin(
            sin(latitude) * cos(angularDistance) +
            cos(latitude) * sin(angularDistance) * cos(bearing)
        )
        let destinationLongitude = longitude + atan2(
            sin(bearing) * sin(angularDistance) * cos(latitude),
            cos(angularDistance) - sin(latitude) * sin(destinationLatitude)
        )

        return CLLocationCoordinate2D(
            latitude: destinationLatitude * 180 / .pi,
            longitude: AircraftHeadingResolver.normalizeDegrees(destinationLongitude * 180 / .pi + 540) - 180
        )
    }

    private func normalizedSearch(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    private func uniqueAirports(_ airports: [RadarAirport]) -> [RadarAirport] {
        var seen: Set<String> = []
        var unique: [RadarAirport] = []

        for airport in airports {
            if seen.insert(airport.id).inserted {
                unique.append(airport)
            }
        }

        return unique
    }

    private func distance(from lhs: CLLocationCoordinate2D,
                          to rhs: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }
}

private final class LastMapCamera {
    var center: CLLocationCoordinate2D = RadarAirport.bangor.coordinate
    var distance: CLLocationDistance = 250_000
}

private struct TrackerChip: View {
    let icon: String
    let text: String

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.thinMaterial, in: Capsule())
    }
}

private struct TrackerStatusChip: View {
    let icon: String
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))

            Circle()
                .fill(color)
                .frame(width: 7, height: 7)

            Text(localizing: text)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.thinMaterial, in: Capsule())
        .accessibilityLabel("\(text), tracker status")
    }
}

private struct PlaneMarkerView: View {
    let heading: Double?
    let isSelected: Bool
    let mapHeadingDegrees: Double

    private let glyphCalibration = AircraftVisualCalibration(
        aircraftType: "DEFAULT",
        assetName: "legacy_plane_glyph",
        assetKind: .custom2D,
        noseDirectionAtZeroDegrees: 0,
        extraYawCorrectionDegrees: 0
    )

    var body: some View {
        let visualRotation = AircraftVisualCalibrationStore.displayRotationDegrees(
            headingDegrees: heading ?? 0,
            calibration: glyphCalibration,
            mapCameraHeadingDegrees: mapHeadingDegrees
        )

        ZStack {
            Circle()
                .fill(isSelected ? Color.orange : Color.red)
                .frame(width: isSelected ? 34 : 30, height: isSelected ? 34 : 30)

            PlaneGlyph()
                .fill(Color.white)
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(visualRotation))
        }
        .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
    }
}

private struct PlaneGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let midX = w / 2

        var path = Path()
        path.move(to: CGPoint(x: midX, y: 0))
        path.addLine(to: CGPoint(x: w * 0.38, y: h * 0.34))
        path.addLine(to: CGPoint(x: w * 0.08, y: h * 0.40))
        path.addLine(to: CGPoint(x: w * 0.08, y: h * 0.56))
        path.addLine(to: CGPoint(x: w * 0.40, y: h * 0.54))
        path.addLine(to: CGPoint(x: w * 0.32, y: h))
        path.addLine(to: CGPoint(x: w * 0.68, y: h))
        path.addLine(to: CGPoint(x: w * 0.60, y: h * 0.54))
        path.addLine(to: CGPoint(x: w * 0.92, y: h * 0.56))
        path.addLine(to: CGPoint(x: w * 0.92, y: h * 0.40))
        path.addLine(to: CGPoint(x: w * 0.62, y: h * 0.34))
        path.closeSubpath()
        return path
    }
}

private struct TrackerSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("showTrails") private var showTrails = true
    @AppStorage("mapStyle") private var mapStyle = "Standard"
    @AppStorage("showLiveAircraftBanner") private var showLiveAircraftBanner = false
    @AppStorage("tracker.airlineFilterMode") private var airlineFilterModeRawValue = AirlineFilterMode.operatingCarrierOnly.rawValue
    @AppStorage(EmergencyAlertCenter.enabledKey) private var emergencyAlertsEnabled = true

    let onUpgrade: () -> Void

    private var airlineFilterMode: Binding<AirlineFilterMode> {
        Binding {
            AirlineFilterMode(rawValue: airlineFilterModeRawValue) ?? .operatingCarrierOnly
        } set: { newValue in
            airlineFilterModeRawValue = newValue.rawValue
            print("[Preferences] saved airlineFilterMode=\(newValue.rawValue)")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Display") {
                    Toggle("Show selected aircraft trail", isOn: $showTrails)
                    Toggle("Show Live Aircraft Banner", isOn: $showLiveAircraftBanner)

                    Picker("Map Style", selection: $mapStyle) {
                        Text("Standard").tag("Standard")
                        Text("Hybrid").tag("Hybrid")
                        Text("Satellite").tag("Satellite")
                    }
                }

                Section {
                    Toggle("Emergency alerts", isOn: $emergencyAlertsEnabled)
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("Buzz and notify when a plane nearby squawks 7500 (hijack), 7600 (lost radio) or 7700 (emergency). Those planes are always shown in red on the map.")
                }

                Section("Filters") {
                    Picker("Airline Match", selection: airlineFilterMode) {
                        ForEach(AirlineFilterMode.allCases) { mode in
                            Text(mode.menuLabel).tag(mode)
                        }
                    }
                }

                Section("Preferences") {
                    Button("Reset Tracker Preferences", role: .destructive) {
                        resetTrackerPreferences()
                    }
                }

                Section("Free Mode") {
                    Text("Free mode uses public ADS-B feeds and refreshes live traffic around the airport you select.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Upgrade") {
                    Button("See Pro Tracking") {
                        dismiss()
                        onUpgrade()
                    }
                }

                Section("Developer") {
                    NavigationLink("Aircraft Direction Calibration") {
                        AircraftDirectionCalibrationView()
                    }

                    NavigationLink("Plane Icon Direction Test") {
                        PlaneIconDirectionTestView()
                    }
                }
            }
            .navigationTitle("Radar Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func resetTrackerPreferences() {
        let defaults = UserDefaults.standard
        [
            "tracker.selectedAirportCode",
            "tracker.selectedAirportName",
            "tracker.selectedAirportCity",
            "tracker.selectedAirportState",
            "tracker.selectedAirportLatitude",
            "tracker.selectedAirportLongitude",
            "tracker.selectedAirlineFilter",
            "tracker.airlineFilterMode",
            "tracker.selectedAudience",
            "tracker.selectedListMode",
            "tracker.selectedFlightListFilter",
            "tracker.showLiveAircraftBanner",
            "tracker.selectedRangeNm",
            "tracker.selectedMapFilter",
            "tracker.selectedPlaneFilter",
            "tracker.lastSelectedAircraftId",
            "showTrails",
            "mapStyle",
            "showLiveAircraftBanner"
        ].forEach { defaults.removeObject(forKey: $0) }

        showTrails = true
        mapStyle = "Standard"
        showLiveAircraftBanner = false
        airlineFilterModeRawValue = AirlineFilterMode.operatingCarrierOnly.rawValue
        defaults.set("BGR", forKey: "tracker.selectedAirportCode")
        defaults.set("Bangor International Airport", forKey: "tracker.selectedAirportName")
        defaults.set("Bangor", forKey: "tracker.selectedAirportCity")
        defaults.set("ME", forKey: "tracker.selectedAirportState")
        defaults.set(44.8074, forKey: "tracker.selectedAirportLatitude")
        defaults.set(-68.8281, forKey: "tracker.selectedAirportLongitude")
        defaults.set(AirlineFilter.american.rawValue, forKey: "tracker.selectedAirlineFilter")
        defaults.set(AircraftAudience.traveler.rawValue, forKey: "tracker.selectedAudience")
        defaults.set("arrivals", forKey: "tracker.selectedListMode")
        defaults.set("Upcoming", forKey: "tracker.selectedFlightListFilter")
        print("[Preferences] reset tracker preferences to defaults")
    }
}

private struct PlaneIconDirectionTestView: View {
    @AppStorage("aircraftCalibration.default_aircraft_icon_v2.noseDirectionAtZeroDegrees")
    private var defaultIconNoseDirection = 90.0
    @State private var selectedHeading = 0.0

    private let testHeadings: [Double] = [0, 45, 90, 135, 180, 225, 270, 315]

    var body: some View {
        Form {
            Section("Default Icon Preview") {
                VStack(spacing: 12) {
                    PlaceholderAircraftMarkerView(
                        headingDegrees: selectedHeading,
                        mapHeadingDegrees: 0,
                        isSelected: true
                    )
                    .frame(width: 80, height: 80)

                    Text("Heading \(Int(selectedHeading)) deg")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("Compass Checks") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 12) {
                    ForEach(testHeadings, id: \.self) { heading in
                        VStack(spacing: 6) {
                            PlaceholderAircraftMarkerView(
                                headingDegrees: heading,
                                mapHeadingDegrees: 0,
                                isSelected: false
                            )
                            .frame(width: 52, height: 52)

                            Text("\(Int(heading)) deg")
                                .font(.caption2.weight(.semibold))
                        }
                        .onTapGesture {
                            selectedHeading = heading
                        }
                    }
                }
                .padding(.vertical, 4)

                Text("0 deg north/up • 90 deg east/right • 180 deg south/down • 270 deg west/left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Icon Nose At Zero") {
                Button("Icon points up at zero") { saveDefaultNoseDirection(0) }
                Button("Icon points up-right at zero") { saveDefaultNoseDirection(45) }
                Button("Icon points right at zero") { saveDefaultNoseDirection(90) }
                Button("Icon points down at zero") { saveDefaultNoseDirection(180) }
                Button("Icon points left at zero") { saveDefaultNoseDirection(270) }

                Text("Current zero nose: \(Int(defaultIconNoseDirection)) deg")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Plane Icon Direction")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saveDefaultNoseDirection(_ direction: Double) {
        defaultIconNoseDirection = direction
        AircraftVisualCalibrationStore.saveOverride(
            assetName: "default_aircraft_icon_v2",
            noseDirectionAtZeroDegrees: direction
        )
    }
}

/// Lines up each American 3D model with the map. Pick a plane type, check
/// that the nose follows the test heading, and fix it with the buttons if not.
private struct AircraftDirectionCalibrationView: View {
    @State private var selectedAsset: AircraftRenderAsset = .americanE175
    @State private var noseDirection = 90.0
    @State private var extraCorrection = 0.0
    @State private var plainPaint = false
    @State private var testHeading = 0.0

    private let testHeadings: [Double] = [0, 45, 90, 135, 180, 225, 270, 315]

    var body: some View {
        Form {
            Section {
                Picker("Plane", selection: $selectedAsset) {
                    ForEach(AircraftRenderAsset.allCases) { asset in
                        Text(asset.displayName).tag(asset)
                    }
                }
                .pickerStyle(.segmented)

                if selectedAsset.isInstalled {
                    Label("Using your 3D model", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("No model file yet: showing the built-in shape", systemImage: "cube.transparent")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("Model files go in Resources/Models/Aircraft/American_\(selectedAsset.displayName). See HOW_TO_ADD_3D_MODELS.md.")
            }

            Section("Preview (seen from above)") {
                VStack(spacing: 14) {
                    // Seen straight down, so "nose points up/right" below
                    // means up/right on screen.
                    Aircraft3DMarkerView(
                        model: AircraftModelDescriptor(
                            style: selectedAsset.fallbackBodyStyle,
                            livery: AircraftLivery.resolve(callsign: "AAL", operatorName: "American Airlines"),
                            asset: selectedAsset.isInstalled ? selectedAsset : nil
                        ),
                        headingDegrees: testHeading,
                        pitchDegrees: 0,
                        rollDegrees: 0,
                        mapHeadingDegrees: 0
                    )
                    .frame(height: 180)
                    .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    // Rebuild the picture whenever a setting changes.
                    .id("\(selectedAsset.rawValue)-\(noseDirection)-\(extraCorrection)-\(plainPaint)")

                    Text("Heading \(Int(testHeading)) deg: the nose should point \(compassWord(testHeading))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }

            Section("Test Heading") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                    ForEach(testHeadings, id: \.self) { heading in
                        Button("\(Int(heading)) deg") {
                            testHeading = heading
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }

            if selectedAsset.isInstalled {
                Section {
                    Button("Nose points up") { saveNoseDirection(0) }
                    Button("Nose points right") { saveNoseDirection(90) }
                    Button("Nose points down") { saveNoseDirection(180) }
                    Button("Nose points left") { saveNoseDirection(270) }

                    Stepper("Fine tune \(Int(extraCorrection)) deg", value: extraCorrectionBinding, in: -45...45, step: 5)
                } header: {
                    Text("Where does the nose point at heading 0?")
                } footer: {
                    Text("Tap 0 deg above. If the nose doesn't point up, tap the button for where it points now. It turns the model so the nose points up.")
                }

                Section {
                    Toggle("Plain white paint (easier to spot)", isOn: plainPaintBinding)
                }
            }
        }
        .navigationTitle("Direction Calibration")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadSettings(for: selectedAsset) }
        .onChange(of: selectedAsset) { _, asset in
            loadSettings(for: asset)
        }
    }

    // Saved as soon as they change, so the preview redraws with the new value.
    private var extraCorrectionBinding: Binding<Double> {
        Binding(
            get: { extraCorrection },
            set: { value in
                UserDefaults.standard.set(value, forKey: Self.correctionKey(selectedAsset))
                extraCorrection = value
            }
        )
    }

    private var plainPaintBinding: Binding<Bool> {
        Binding(
            get: { plainPaint },
            set: { value in
                UserDefaults.standard.set(value, forKey: Self.plainPaintKey(selectedAsset))
                plainPaint = value
            }
        )
    }

    private static func correctionKey(_ asset: AircraftRenderAsset) -> String {
        "aircraftCalibration.\(asset.modelName).extraYawCorrectionDegrees"
    }

    private static func plainPaintKey(_ asset: AircraftRenderAsset) -> String {
        "aircraftModel.\(asset.modelName).plainPaint"
    }

    private func loadSettings(for asset: AircraftRenderAsset) {
        let calibration = asset.visualCalibration
        noseDirection = calibration.noseDirectionAtZeroDegrees
        extraCorrection = calibration.extraYawCorrectionDegrees
        plainPaint = asset.prefersHighVisibilityMaterials
    }

    /// `observed` is where the nose points on screen at heading 0
    /// (0 up, 90 right…). Turn the saved setting by that much so it points up.
    private func saveNoseDirection(_ observed: Double) {
        let updated = AircraftHeadingResolver.normalizeDegrees(noseDirection + observed)
        AircraftVisualCalibrationStore.saveOverride(
            assetName: selectedAsset.modelName,
            noseDirectionAtZeroDegrees: updated
        )
        noseDirection = updated
        testHeading = 0
    }

    private func compassWord(_ heading: Double) -> String {
        let words = ["up", "up-right", "right", "down-right", "down", "down-left", "left", "up-left"]
        let index = Int((heading / 45).rounded()) % words.count
        return words[index]
    }
}

private struct UpgradeView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Airwaytracker Free")
                    .font(.title2.weight(.bold))

                Text("Free tracking stays focused on public live ADS-B sources, airport search, route direction, and the plane history trail.")
                    .foregroundStyle(.secondary)

                Divider()

                Text("Pro can build on this later with:")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 10) {
                    Label("Higher-priority or premium tracking feeds", systemImage: "dot.radiowaves.left.and.right")
                    Label("Longer route history and saved watches", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    Label("Richer dispatch and gate context", systemImage: "building.2.crop.circle")
                }
                .font(.subheadline)

                Spacer()

                Button("Keep Using Free Tracking") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .navigationTitle("Upgrade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private extension Array {
    func prefixArray(_ maxLength: Int) -> [Element] {
        Array(prefix(maxLength))
    }
}

struct MapairplaneView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            MapairplaneView()
        }
    }
}

/// The plane being replayed, kept apart from the map's selection so the
/// replay stays open even if the plane drops off the radar.
private struct FlightReplayTarget: Identifiable {
    let id: String
    let title: String
    let subtitle: String?

    init(aircraft: Aircraft, route: FlightRoute?) {
        id = aircraft.icao24.lowercased()
        let callsign = aircraft.callsign?.trimmingCharacters(in: .whitespaces)
        title = (callsign?.isEmpty == false ? callsign : nil) ?? aircraft.registration ?? aircraft.icao24.uppercased()
        subtitle = route?.label
    }
}
