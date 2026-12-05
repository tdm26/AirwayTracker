//
//  MapLayers.swift
//  Airwaytracker
//
//  Extra things you can switch on over the live map from one "Layers"
//  button: rain radar, the day/night line, runways and controlled airspace.
//

import Foundation
import SwiftUI
import MapKit
import UIKit

// MARK: - Which layers are on

/// The "Layers" button: a short menu of on/off switches.
struct MapLayersMenu: View {
    @AppStorage("mapLayers.radar") private var radar = false
    @AppStorage("mapLayers.dayNight") private var dayNight = false
    @AppStorage("mapLayers.runways") private var runways = false
    @AppStorage("mapLayers.airspace") private var airspace = false
    // Paid tier: always unlocked while PaidTier.isEnabled is false.
    @ObservedObject private var entitlements = Entitlements.shared
    @State private var showPaywall = false

    private var activeCount: Int {
        [radar, dayNight, runways, airspace].filter { $0 }.count
    }

    var body: some View {
        Menu {
            if entitlements.isUnlocked(.rainRadar) {
                Toggle(isOn: $radar) {
                    Label("Rain radar", systemImage: "cloud.rain")
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Label("Rain radar (\(PaidTier.displayName))", systemImage: "lock.fill")
                }
            }
            Toggle(isOn: $dayNight) {
                Label("Day and night", systemImage: "sun.and.horizon")
            }
            Toggle(isOn: $runways) {
                Label("Runways", systemImage: "road.lanes")
            }
            Toggle(isOn: $airspace) {
                Label("Airspace (US)", systemImage: "circle.dashed")
            }
        } label: {
            Label(activeCount > 0 ? "Layers \(activeCount)" : "Layers", systemImage: "square.3.layers.3d")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    activeCount > 0 ? AnyShapeStyle(Color.blue.opacity(0.18)) : AnyShapeStyle(.thinMaterial),
                    in: Capsule()
                )
        }
        .accessibilityLabel(activeCount > 0 ? "Map layers, \(activeCount) on" : "Map layers")
        .sheet(isPresented: $showPaywall) { PaywallView(highlight: .rainRadar) }
        .onAppear {
            // If Pro lapsed, don't leave radar running from an earlier session.
            if radar && !entitlements.isUnlocked(.rainRadar) { radar = false }
        }
    }
}

// MARK: - Day / night

enum DayNightShade {
    /// The parts of the world where the sun is down at `date`, as a few
    /// polygons (split so none of them crosses the date line).
    static func nightPolygons(at date: Date) -> [[CLLocationCoordinate2D]] {
        let sun = subsolarPoint(at: date)
        // Keep away from exactly 0 so tan() never blows up at the equinox.
        var declination = sun.latitude
        if abs(declination) < 0.1 { declination = declination < 0 ? -0.1 : 0.1 }
        let tanDec = tan(declination * .pi / 180)

        // When the sun is north of the equator the south pole is dark, and the other way around.
        let darkPoleLatitude: Double = declination > 0 ? -84 : 84

        func terminatorLatitude(longitude: Double) -> Double {
            let hourAngle = (longitude - sun.longitude) * .pi / 180
            let lat = atan(-cos(hourAngle) / tanDec) * 180 / .pi
            return min(max(lat, -84), 84)
        }

        let bands: [(Double, Double)] = [(-180, -90), (-90, 0), (0, 90), (90, 180)]
        return bands.map { start, end in
            var points: [CLLocationCoordinate2D] = []
            var lon = start
            while lon <= end {
                points.append(CLLocationCoordinate2D(latitude: terminatorLatitude(longitude: lon), longitude: lon))
                lon += 2
            }
            points.append(CLLocationCoordinate2D(latitude: darkPoleLatitude, longitude: end))
            points.append(CLLocationCoordinate2D(latitude: darkPoleLatitude, longitude: start))
            return points
        }
    }

    /// Where the sun is straight overhead (low-precision solar formula,
    /// good to well under a degree, which is plenty for a shading line).
    static func subsolarPoint(at date: Date) -> CLLocationCoordinate2D {
        let julianDay = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let n = julianDay - 2_451_545.0
        let meanLongitude = (280.460 + 0.9856474 * n).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = ((357.528 + 0.9856003 * n).truncatingRemainder(dividingBy: 360)) * .pi / 180
        let eclipticLongitude = (meanLongitude + 1.915 * sin(meanAnomaly) + 0.020 * sin(2 * meanAnomaly)) * .pi / 180
        let obliquity = (23.439 - 0.0000004 * n) * .pi / 180

        let declination = asin(sin(obliquity) * sin(eclipticLongitude))
        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude), cos(eclipticLongitude))

        // Greenwich sidereal time, in degrees.
        let gmst = (280.46061837 + 360.98564736629 * n).truncatingRemainder(dividingBy: 360)
        var longitude = rightAscension * 180 / .pi - gmst
        longitude = (longitude + 540).truncatingRemainder(dividingBy: 360) - 180

        return CLLocationCoordinate2D(latitude: declination * 180 / .pi, longitude: longitude)
    }
}

// MARK: - Runways and airspace (FAA open data)

struct RunwayShape: Identifiable {
    let id: String
    let designator: String
    let outline: [CLLocationCoordinate2D]
    /// Runway numbers painted at each end, placed just off the threshold.
    let endLabels: [(text: String, coordinate: CLLocationCoordinate2D)]
}

struct AirspaceShape: Identifiable {
    let id: String
    let airspaceClass: String
    let name: String
    let outline: [CLLocationCoordinate2D]

    var color: Color {
        switch airspaceClass {
        case "B": return .blue
        case "C": return .purple
        default: return .cyan
        }
    }
}

/// Loads runways and Class B/C/D airspace around an airport from the
/// FAA's public ArcGIS data. US airports only; elsewhere it just shows nothing.
@MainActor
final class AirportLayersService: ObservableObject {
    @Published private(set) var runways: [RunwayShape] = []
    @Published private(set) var airspace: [AirspaceShape] = []

    private var runwaysKey: String?
    private var airspaceKey: String?

    private static let base = "https://services6.arcgis.com/ssFJjBXIUyZDrSYZ/arcgis/rest/services"

    func loadRunways(around center: CLLocationCoordinate2D) async {
        let key = Self.key(center)
        guard key != runwaysKey else { return }
        runwaysKey = key

        // Roughly 25 miles around the airport: the airport itself and its neighbours.
        guard let features = await Self.query(
            layer: "Runways",
            center: center,
            halfSpanDegrees: 0.35,
            outFields: "GLOBAL_ID,DESIGNATOR,LENGTH",
            whereClause: "LENGTH >= 3000"
        ) else {
            runwaysKey = nil
            return
        }

        runways = features.compactMap { feature in
            guard let outline = feature.rings.first, outline.count >= 4 else { return nil }
            let designator = feature.properties["DESIGNATOR"] as? String ?? ""
            let id = feature.properties["GLOBAL_ID"] as? String ?? UUID().uuidString
            return RunwayShape(
                id: id,
                designator: designator,
                outline: outline,
                endLabels: Self.endLabels(designator: designator, outline: outline)
            )
        }
    }

    func loadAirspace(around center: CLLocationCoordinate2D) async {
        let key = Self.key(center)
        guard key != airspaceKey else { return }
        airspaceKey = key

        guard let features = await Self.query(
            layer: "Class_Airspace",
            center: center,
            halfSpanDegrees: 1.5,
            outFields: "GLOBAL_ID,NAME,CLASS",
            whereClause: "CLASS IN ('B','C','D')"
        ) else {
            airspaceKey = nil
            return
        }

        airspace = features.flatMap { feature -> [AirspaceShape] in
            let id = feature.properties["GLOBAL_ID"] as? String ?? UUID().uuidString
            let airspaceClass = feature.properties["CLASS"] as? String ?? ""
            let name = feature.properties["NAME"] as? String ?? ""
            return feature.rings.enumerated().compactMap { index, ring in
                guard ring.count >= 3 else { return nil }
                return AirspaceShape(id: "\(id)-\(index)", airspaceClass: airspaceClass, name: name, outline: ring)
            }
        }
    }

    // MARK: Helpers

    private static func key(_ center: CLLocationCoordinate2D) -> String {
        String(format: "%.2f,%.2f", center.latitude, center.longitude)
    }

    private struct Feature {
        let properties: [String: Any]
        let rings: [[CLLocationCoordinate2D]]
    }

    private static func query(
        layer: String,
        center: CLLocationCoordinate2D,
        halfSpanDegrees: Double,
        outFields: String,
        whereClause: String
    ) async -> [Feature]? {
        let lonSpan = halfSpanDegrees / max(cos(center.latitude * .pi / 180), 0.2)
        let envelope = String(
            format: "%.4f,%.4f,%.4f,%.4f",
            center.longitude - lonSpan, center.latitude - halfSpanDegrees,
            center.longitude + lonSpan, center.latitude + halfSpanDegrees
        )

        guard var components = URLComponents(string: "\(base)/\(layer)/FeatureServer/0/query") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "where", value: whereClause),
            URLQueryItem(name: "geometry", value: envelope),
            URLQueryItem(name: "geometryType", value: "esriGeometryEnvelope"),
            URLQueryItem(name: "inSR", value: "4326"),
            URLQueryItem(name: "spatialRel", value: "esriSpatialRelIntersects"),
            URLQueryItem(name: "outFields", value: outFields),
            URLQueryItem(name: "returnGeometry", value: "true"),
            URLQueryItem(name: "outSR", value: "4326"),
            URLQueryItem(name: "geometryPrecision", value: "5"),
            URLQueryItem(name: "f", value: "geojson")
        ]
        guard let url = components.url else { return nil }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let features = json["features"] as? [[String: Any]] else {
                print("[MapLayers] \(layer) query returned no features")
                return nil
            }
            print("[MapLayers] \(layer) loaded \(features.count) shapes")
            return features.map { feature in
                Feature(
                    properties: feature["properties"] as? [String: Any] ?? [:],
                    rings: outerRings(from: feature["geometry"] as? [String: Any])
                )
            }
        } catch {
            print("[MapLayers] \(layer) query failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Outer rings of a GeoJSON Polygon or MultiPolygon (holes are skipped).
    private static func outerRings(from geometry: [String: Any]?) -> [[CLLocationCoordinate2D]] {
        guard let geometry, let type = geometry["type"] as? String else { return [] }

        func ring(_ raw: Any?) -> [CLLocationCoordinate2D]? {
            guard let points = raw as? [[Double]] else { return nil }
            return points.compactMap { point in
                point.count >= 2 ? CLLocationCoordinate2D(latitude: point[1], longitude: point[0]) : nil
            }
        }

        switch type {
        case "Polygon":
            guard let rings = geometry["coordinates"] as? [Any], let outer = ring(rings.first) else { return [] }
            return [outer]
        case "MultiPolygon":
            guard let polygons = geometry["coordinates"] as? [[Any]] else { return [] }
            return polygons.compactMap { ring($0.first) }
        default:
            return []
        }
    }

    /// Puts "15" at the end a plane lands from when using runway 15, and so on.
    private static func endLabels(designator: String, outline: [CLLocationCoordinate2D]) -> [(text: String, coordinate: CLLocationCoordinate2D)] {
        let ends = designator.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) }
        guard ends.count == 2, let endA = shortEdgeMidpoints(outline) else { return [] }

        let (p1, p2) = endA
        let bearing1to2 = bearing(from: p1, to: p2)

        func heading(of label: String) -> Double? {
            let digits = label.prefix { $0.isNumber }
            guard let number = Double(digits) else { return nil }
            return number * 10
        }

        // The label whose heading points from p1 towards p2 belongs at p1.
        guard let headingA = heading(of: ends[0]) else { return [] }
        let firstAtP1 = angleDifference(headingA, bearing1to2) < 90
        return firstAtP1
            ? [(ends[0], p1), (ends[1], p2)]
            : [(ends[1], p1), (ends[0], p2)]
    }

    private static func shortEdgeMidpoints(_ outline: [CLLocationCoordinate2D]) -> (CLLocationCoordinate2D, CLLocationCoordinate2D)? {
        var points = outline
        if let first = points.first, let last = points.last,
           first.latitude == last.latitude, first.longitude == last.longitude {
            points.removeLast()
        }
        guard points.count == 4 else {
            // Not a simple rectangle: fall back to the two points farthest apart.
            var best: (CLLocationCoordinate2D, CLLocationCoordinate2D)?
            var bestDistance = 0.0
            for i in points.indices {
                for j in points.indices where j > i {
                    let d = distance(points[i], points[j])
                    if d > bestDistance { bestDistance = d; best = (points[i], points[j]) }
                }
            }
            return best
        }

        func mid(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
        }

        // Edges 0-1 / 2-3 versus 1-2 / 3-0: the shorter pair are the runway ends.
        if distance(points[0], points[1]) < distance(points[1], points[2]) {
            return (mid(points[0], points[1]), mid(points[2], points[3]))
        } else {
            return (mid(points[1], points[2]), mid(points[3], points[0]))
        }
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    private static func angleDifference(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 360)
        return diff > 180 ? 360 - diff : diff
    }
}

// MARK: - Rain radar (RainViewer)

/// Keeps track of the newest RainViewer radar picture and downloads its tiles.
///
/// RainViewer's free API: past radar only, zoom 7 at most, one colour
/// scheme ("Universal Blue", id 2), about 100 requests a minute.
@MainActor
final class RadarTileStore: ObservableObject {
    static let maxZoom = 7
    static let tileSize = 512

    @Published private(set) var frameTime: Date?
    @Published private(set) var images: [String: UIImage] = [:]
    @Published private(set) var failed = false

    private var host: String?
    private var path: String?
    private var lastFrameCheck: Date?
    private var inFlight: Set<String> = []

    private struct WeatherMaps: Decodable {
        struct Radar: Decodable { let past: [Frame] }
        struct Frame: Decodable { let time: TimeInterval; let path: String }
        let host: String
        let radar: Radar
    }

    /// Fetches the latest radar frame list, at most every 5 minutes.
    func refreshFrameIfNeeded() async {
        if let lastFrameCheck, Date().timeIntervalSince(lastFrameCheck) < 300, path != nil { return }
        lastFrameCheck = Date()

        guard let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json") else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let maps = try JSONDecoder().decode(WeatherMaps.self, from: data)
            guard let latest = maps.radar.past.last else { return }
            if latest.path != path {
                host = maps.host
                path = latest.path
                images = [:]
                frameTime = Date(timeIntervalSince1970: latest.time)
                print("[MapLayers] radar frame \(latest.path)")
            }
            failed = false
        } catch {
            failed = path == nil
            print("[MapLayers] radar frame list failed: \(error.localizedDescription)")
        }
    }

    func image(for tile: RadarTile) -> UIImage? {
        images[tile.key]
    }

    /// Tiles the map is showing right now, so trimming the memory cache
    /// never drops a picture that's on screen (that made the radar flicker).
    private var wantedKeys: Set<String> = []

    func load(_ tiles: [RadarTile]) {
        wantedKeys = Set(tiles.map(\.key))
        guard let host, let path else { return }
        for tile in tiles where images[tile.key] == nil && !inFlight.contains(tile.key) {
            // {host}{path}/{size}/{z}/{x}/{y}/{color}/{smooth}_{snow}.png
            guard let url = URL(string: "\(host)\(path)/\(Self.tileSize)/\(tile.z)/\(tile.x)/\(tile.y)/2/1_1.png") else { continue }
            inFlight.insert(tile.key)
            let framePath = path
            Task {
                defer { inFlight.remove(tile.key) }
                guard let result = try? await URLSession.shared.data(from: url),
                      (result.1 as? HTTPURLResponse)?.statusCode == 200,
                      let image = UIImage(data: result.0),
                      framePath == self.path else { return }
                // Keep memory small: only the most recent few dozen tiles.
                if images.count > 40 {
                    let keep = wantedKeys
                    images = images.filter { keep.contains($0.key) }
                }
                images[tile.key] = image
            }
        }
    }
}

struct RadarTile: Hashable {
    let z: Int
    let x: Int
    let y: Int

    var key: String { "\(z)/\(x)/\(y)" }

    /// The four corners of the tile on the map, clockwise from top-left.
    var corners: [CLLocationCoordinate2D] {
        [
            Self.coordinate(x: Double(x), y: Double(y), z: z),
            Self.coordinate(x: Double(x + 1), y: Double(y), z: z),
            Self.coordinate(x: Double(x + 1), y: Double(y + 1), z: z),
            Self.coordinate(x: Double(x), y: Double(y + 1), z: z)
        ]
    }

    static func coordinate(x: Double, y: Double, z: Int) -> CLLocationCoordinate2D {
        let n = pow(2.0, Double(z))
        let lon = x / n * 360 - 180
        let lat = atan(sinh(.pi * (1 - 2 * y / n))) * 180 / .pi
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Tiles covering a square of `radiusMeters` around `center`, at a zoom
    /// where a few tiles fill the screen. Never more than 16 tiles.
    static func covering(center: CLLocationCoordinate2D, radiusMeters: Double) -> [RadarTile] {
        let earth = 40_075_016.0 * max(cos(center.latitude * .pi / 180), 0.1)
        let idealZoom = log2(earth / max(radiusMeters, 1))
        let z = min(max(Int(idealZoom.rounded(.down)), 1), RadarTileStore.maxZoom)
        let n = pow(2.0, Double(z))

        func tileX(_ lon: Double) -> Int { Int(floor((lon + 180) / 360 * n)) }
        func tileY(_ lat: Double) -> Int {
            let clamped = min(max(lat, -85), 85) * .pi / 180
            return Int(floor((1 - log(tan(clamped) + 1 / cos(clamped)) / .pi) / 2 * n))
        }

        let latSpan = radiusMeters / 111_000
        let lonSpan = latSpan / max(cos(center.latitude * .pi / 180), 0.1)
        let maxIndex = Int(n) - 1

        let minX = max(tileX(center.longitude - lonSpan), 0)
        let maxX = min(tileX(center.longitude + lonSpan), maxIndex)
        let minY = max(tileY(center.latitude + latSpan), 0)
        let maxY = min(tileY(center.latitude - latSpan), maxIndex)
        guard minX <= maxX, minY <= maxY else { return [] }

        var tiles: [RadarTile] = []
        for x in minX...maxX {
            for y in minY...maxY {
                tiles.append(RadarTile(z: z, x: x, y: y))
            }
        }

        // Nearest tiles first, capped so we stay well inside RainViewer's limits.
        let centerX = (center.longitude + 180) / 360 * n
        let centerY = Double(tileY(center.latitude))
        return Array(
            tiles.sorted {
                hypot(Double($0.x) + 0.5 - centerX, Double($0.y) + 0.5 - centerY) <
                hypot(Double($1.x) + 0.5 - centerX, Double($1.y) + 0.5 - centerY)
            }
            .prefix(16)
        )
    }
}

/// Camera info for the radar overlay. Kept apart from the map screen's
/// own state so panning only redraws the radar, not the whole screen.
@MainActor
final class RadarCameraTicker: ObservableObject {
    @Published var center = RadarAirport.bangor.coordinate
    @Published var distance: CLLocationDistance = 250_000
}

/// Draws radar tiles on top of the map, lined up with it using the map's
/// own projection, so it stays in place when you pan, zoom, rotate or tilt.
struct RadarOverlayView: View {
    /// The map must be given this coordinate space name.
    static let coordinateSpaceName = "mapLayers.map"

    let proxy: MapProxy
    @ObservedObject var camera: RadarCameraTicker
    @ObservedObject var store: RadarTileStore

    private var tiles: [RadarTile] {
        // Distance is how far the camera is from the ground; the visible
        // area is roughly that wide, a bit more when the map is tilted.
        RadarTile.covering(center: camera.center, radiusMeters: camera.distance)
    }

    var body: some View {
        let tiles = tiles
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(tiles, id: \.self) { tile in
                if let image = store.image(for: tile),
                   let transform = projection(for: tile) {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: CGFloat(RadarTileStore.tileSize), height: CGFloat(RadarTileStore.tileSize))
                        .projectionEffect(transform)
                }
            }
        }
        .opacity(0.6)
        .allowsHitTesting(false)
        .onChange(of: tiles) { _, newTiles in
            store.load(newTiles)
        }
        .task {
            await store.refreshFrameIfNeeded()
            store.load(tiles)
            // Pick up new radar pictures while the map stays open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                // Nothing to download while the app is closed.
                guard AppActivity.shared.isActive else { continue }
                await store.refreshFrameIfNeeded()
                store.load(self.tiles)
            }
        }
    }

    /// The perspective transform that stretches a square tile image onto the
    /// four screen points of its corners (works for flat and tilted maps).
    private func projection(for tile: RadarTile) -> ProjectionTransform? {
        let points = tile.corners.compactMap { proxy.convert($0, to: .named(RadarOverlayView.coordinateSpaceName)) }
        guard points.count == 4 else { return nil }
        return Self.squareToQuad(points, size: CGFloat(RadarTileStore.tileSize))
    }

    static func squareToQuad(_ p: [CGPoint], size: CGFloat) -> ProjectionTransform? {
        let (x0, y0) = (p[0].x, p[0].y)
        let (x1, y1) = (p[1].x, p[1].y)
        let (x2, y2) = (p[2].x, p[2].y)
        let (x3, y3) = (p[3].x, p[3].y)

        let sx = x0 - x1 + x2 - x3
        let sy = y0 - y1 + y2 - y3
        var g: CGFloat = 0, h: CGFloat = 0

        if abs(sx) > 0.0001 || abs(sy) > 0.0001 {
            let dx1 = x1 - x2, dx2 = x3 - x2
            let dy1 = y1 - y2, dy2 = y3 - y2
            let det = dx1 * dy2 - dx2 * dy1
            guard abs(det) > 0.0001 else { return nil }
            g = (sx * dy2 - dx2 * sy) / det
            h = (dx1 * sy - sx * dy1) / det
        }

        let a = x1 - x0 + g * x1
        let b = x3 - x0 + h * x3
        let d = y1 - y0 + g * y1
        let e = y3 - y0 + h * y3

        var t = ProjectionTransform()
        t.m11 = a / size; t.m12 = d / size; t.m13 = g / size
        t.m21 = b / size; t.m22 = e / size; t.m23 = h / size
        t.m31 = x0;       t.m32 = y0;       t.m33 = 1
        guard [t.m11, t.m12, t.m21, t.m22, t.m31, t.m32].allSatisfy({ $0.isFinite }) else { return nil }
        return t
    }
}

/// Small caption shown at the bottom of the map while the radar is on.
struct RadarLegendView: View {
    @ObservedObject var store: RadarTileStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "cloud.rain.fill")
                .foregroundStyle(.blue)
            if store.failed {
                Text("Rain radar unavailable right now")
            } else if let frameTime = store.frameTime {
                Text("Rain radar, \(frameTime, style: .relative) ago")
            } else {
                Text("Loading rain radar…")
            }
            Text("RainViewer")
                .foregroundStyle(.secondary)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.thinMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Plane clusters

/// Several planes close together on a zoomed-out map, drawn as one bubble
/// with a count. Tapping it zooms in so the planes split apart.
struct AircraftCluster: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let count: Int
}

enum AircraftClusterer {
    /// Splits planes into ones drawn on their own and clusters.
    /// - cellDegrees: size of a grid square in degrees of latitude. 0 turns
    ///   clustering off (zoomed in), so every plane is drawn.
    /// - referenceLatitude: keeps grid squares roughly square on screen.
    /// - keepSeparate: planes never hidden in a cluster (the one you picked,
    ///   planes squawking an emergency).
    static func group(
        _ aircraft: [Aircraft],
        cellDegrees: Double,
        referenceLatitude: Double,
        keepSeparate: (Aircraft) -> Bool
    ) -> (planes: [Aircraft], clusters: [AircraftCluster]) {
        guard cellDegrees > 0, aircraft.count > 1 else { return (aircraft, []) }

        let lonCell = cellDegrees / max(0.2, cos(referenceLatitude * .pi / 180))
        var planes: [Aircraft] = []
        var cells: [String: [Aircraft]] = [:]
        var cellOrder: [String] = []

        for plane in aircraft {
            if keepSeparate(plane) {
                planes.append(plane)
                continue
            }
            let row = Int((plane.coordinate.latitude / cellDegrees).rounded(.down))
            let col = Int((plane.coordinate.longitude / lonCell).rounded(.down))
            let key = "\(row)_\(col)"
            if cells[key] == nil { cellOrder.append(key) }
            cells[key, default: []].append(plane)
        }

        var clusters: [AircraftCluster] = []
        for key in cellOrder {
            guard let members = cells[key] else { continue }
            if members.count == 1 {
                planes.append(members[0])
                continue
            }
            let lat = members.reduce(0.0) { $0 + $1.coordinate.latitude } / Double(members.count)
            let lon = members.reduce(0.0) { $0 + $1.coordinate.longitude } / Double(members.count)
            clusters.append(AircraftCluster(
                id: "cluster-\(key)",
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                count: members.count
            ))
        }
        return (planes, clusters)
    }

    /// Grid size for the visible map height (degrees of latitude). Snapped to
    /// powers of two so it only changes a few times while zooming, not on
    /// every frame. Only zoomed out past the default airport view (about
    /// 2.8° tall), so planes around the airport are never hidden.
    static func cellDegrees(forVisibleLatitudeSpan span: Double) -> Double {
        guard span.isFinite, span > 4 else { return 0 }
        let snapped = pow(2, log2(span).rounded())
        return snapped / 12
    }
}

/// The bubble drawn for a cluster: the number of planes inside.
struct AircraftClusterBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 32, minHeight: 32)
            .background(Capsule().fill(AppTheme.accent))
            .overlay(Capsule().stroke(Color.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}
