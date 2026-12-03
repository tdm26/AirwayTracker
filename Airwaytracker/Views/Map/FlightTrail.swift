//
//  FlightTrail.swift
//  Airwaytracker
//
//  The trail a tapped plane leaves on the map: its flown path, colored by
//  altitude like Flightradar24 (orange low, green, cyan, blue, purple high),
//  over a soft white smoke band.
//

import CoreLocation
import SwiftUI

struct FlightTrailSegment: Identifiable {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
    let color: Color
}

enum FlightTrail {
    /// Altitude bands used for coloring, in feet.
    static let legend: [(label: String, feet: Double)] = [
        ("0", 0), ("5k", 5_000), ("10k", 10_000), ("20k", 20_000), ("30k", 30_000), ("40k", 40_000)
    ]

    /// Splits the trail into runs of the same altitude color. Each run starts
    /// on the previous run's last point so the line has no gaps.
    static func segments(
        coordinates: [CLLocationCoordinate2D],
        altitudesMeters: [Double?],
        currentPosition: CLLocationCoordinate2D?,
        currentAltitudeMeters: Double?
    ) -> [FlightTrailSegment] {
        var points = coordinates
        var altitudes = altitudesMeters.count == coordinates.count
            ? altitudesMeters
            : Array(repeating: nil, count: coordinates.count)

        // Reach all the way to the plane's smoothed position on screen.
        if let currentPosition {
            points.append(currentPosition)
            altitudes.append(currentAltitudeMeters)
        }

        guard points.count > 1 else { return [] }

        // Fill gaps in altitude with the nearest known value before them.
        var lastKnown = altitudes.first { $0 != nil } ?? nil
        let filledFeet: [Double?] = altitudes.map { value in
            if let value { lastKnown = value }
            return lastKnown.map { $0 / 0.3048 }
        }

        var segments: [FlightTrailSegment] = []
        var run: [CLLocationCoordinate2D] = [points[0]]
        var runBand = band(forFeet: filledFeet[0])

        for index in 1..<points.count {
            let pointBand = band(forFeet: filledFeet[index])
            run.append(points[index])
            if pointBand != runBand || index == points.count - 1 {
                segments.append(FlightTrailSegment(id: segments.count, coordinates: run, color: color(forBand: runBand)))
                run = [points[index]]
                runBand = pointBand
            }
        }

        return segments
    }

    /// 1,000 ft steps so the color changes smoothly along a climb.
    private static func band(forFeet feet: Double?) -> Int {
        guard let feet else { return -1 }
        return Int(max(0, min(feet, 45_000)) / 1_000)
    }

    private static func color(forBand band: Int) -> Color {
        guard band >= 0 else { return Color.gray }
        return color(forFeet: Double(band) * 1_000 + 500)
    }

    /// Orange near the ground → yellow → green → cyan → blue → purple at 40,000 ft+.
    static func color(forFeet feet: Double) -> Color {
        let stops: [(feet: Double, hue: Double)] = [
            (0, 0.07), (5_000, 0.15), (10_000, 0.33), (20_000, 0.5), (30_000, 0.63), (40_000, 0.8)
        ]
        let clamped = max(0, min(feet, 40_000))
        var hue = stops.last!.hue
        for index in 1..<stops.count where clamped <= stops[index].feet {
            let lower = stops[index - 1]
            let upper = stops[index]
            let fraction = (clamped - lower.feet) / (upper.feet - lower.feet)
            hue = lower.hue + (upper.hue - lower.hue) * fraction
            break
        }
        return Color(hue: hue, saturation: 0.9, brightness: 0.95)
    }
}

/// Small altitude color key shown while a plane's trail is on the map.
struct FlightTrailLegend: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.up.and.down")
                .font(.caption2.weight(.bold))
            ForEach(FlightTrail.legend, id: \.feet) { stop in
                VStack(spacing: 2) {
                    Capsule()
                        .fill(FlightTrail.color(forFeet: stop.feet))
                        .frame(width: 22, height: 5)
                    Text(stop.label)
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                }
            }
            Text("ft")
                .font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.thinMaterial, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trail color shows altitude: orange low, blue and purple high")
    }
}
