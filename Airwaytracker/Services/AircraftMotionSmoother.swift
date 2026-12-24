//
//  AircraftMotionSmoother.swift
//  Airwaytracker
//

import CoreLocation
import Foundation

struct AircraftMotionSmoother {
    private struct Track {
        var start: Aircraft
        var target: Aircraft
        var startTime: Date
        var targetTime: Date
    }

    private var tracks: [String: Track] = [:]

    mutating func ingest(snapshot: [Aircraft], at date: Date, interpolationInterval: TimeInterval) {
        let activeIDs = Set(snapshot.map(\.icao24))
        tracks = tracks.filter { activeIDs.contains($0.key) }

        for aircraft in snapshot {
            let start = currentAircraft(for: aircraft.icao24, at: date) ?? aircraft
            let targetTime = date.addingTimeInterval(max(2, interpolationInterval))
            let turnRate = headingChangeRate(from: start, to: aircraft, over: max(1, interpolationInterval))

            var smoothedStart = start
            var smoothedTarget = aircraft
            smoothedTarget.coordinate = Self.predictedCoordinate(for: aircraft, at: targetTime)
            smoothedStart.headingChangeDegreesPerSecond = turnRate
            smoothedTarget.headingChangeDegreesPerSecond = turnRate

            tracks[aircraft.icao24] = Track(
                start: smoothedStart,
                target: smoothedTarget,
                startTime: date,
                targetTime: targetTime
            )
        }
    }

    func aircraft(at date: Date) -> [Aircraft] {
        tracks.values.map { aircraft(for: $0, at: date) }
    }

    /// Where the plane should be at `date`. A radar fix is already a few
    /// seconds old when it arrives, and gliding toward it kept every plane a
    /// mile or two behind the real one; aiming ahead along its track doesn't.
    static func predictedCoordinate(for aircraft: Aircraft, at date: Date) -> CLLocationCoordinate2D {
        guard aircraft.isOnGround != true,
              let measuredAt = aircraft.positionTimestamp,
              let speed = aircraft.speedKnots, speed >= 60, speed < 1_500,
              let track = AircraftHeadingResolver.validHeading(aircraft.heading) else {
            return aircraft.coordinate
        }
        // Without a new fix, hold after this long rather than fly on blindly.
        let seconds = min(max(0, date.timeIntervalSince(measuredAt)), 60)
        let nauticalMiles = speed * seconds / 3_600
        let radians = track * .pi / 180
        let latitude = aircraft.coordinate.latitude + nauticalMiles * cos(radians) / 60
        let shrink = max(0.05, cos(aircraft.coordinate.latitude * .pi / 180))
        let longitude = aircraft.coordinate.longitude + nauticalMiles * sin(radians) / (60 * shrink)
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func shortestAngleDelta(from old: Double, to new: Double) -> Double {
        var delta = (new - old).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    private func currentAircraft(for id: String, at date: Date) -> Aircraft? {
        guard let track = tracks[id] else { return nil }
        return aircraft(for: track, at: date)
    }

    private func aircraft(for track: Track, at date: Date) -> Aircraft {
        let total = track.targetTime.timeIntervalSince(track.startTime)
        let elapsed = date.timeIntervalSince(track.startTime)
        let progress = total <= 0 ? 1 : max(0, min(1, elapsed / total))

        var aircraft = track.target
        aircraft.coordinate = CLLocationCoordinate2D(
            latitude: interpolate(track.start.coordinate.latitude, track.target.coordinate.latitude, progress: progress),
            longitude: interpolate(track.start.coordinate.longitude, track.target.coordinate.longitude, progress: progress)
        )
        aircraft.altitude = interpolate(track.start.altitude, track.target.altitude, progress: progress)
        aircraft.speedKnots = interpolate(track.start.speedKnots, track.target.speedKnots, progress: progress)
        aircraft.verticalRateFPM = interpolate(track.start.verticalRateFPM, track.target.verticalRateFPM, progress: progress)

        if let heading = interpolatedHeading(from: track.start, to: track.target, progress: progress) {
            aircraft.displayHeadingDegrees = heading
        }

        return aircraft
    }

    private func interpolatedHeading(from start: Aircraft, to target: Aircraft, progress: Double) -> Double? {
        guard let targetHeading = target.displayHeading else { return start.displayHeading }
        guard let startHeading = start.displayHeading else { return targetHeading }

        let delta = Self.shortestAngleDelta(from: startHeading, to: targetHeading)
        return normalizedDegrees(startHeading + delta * progress)
    }

    private func headingChangeRate(from start: Aircraft, to target: Aircraft, over seconds: TimeInterval) -> Double? {
        guard
            let startHeading = start.displayHeading,
            let targetHeading = target.displayHeading
        else {
            return nil
        }

        return Self.shortestAngleDelta(from: startHeading, to: targetHeading) / seconds
    }

    private func interpolate(_ start: Double, _ target: Double, progress: Double) -> Double {
        start + (target - start) * progress
    }

    private func interpolate(_ start: Double?, _ target: Double?, progress: Double) -> Double? {
        guard let target else { return start }
        guard let start else { return target }
        return interpolate(start, target, progress: progress)
    }

    private func normalizedDegrees(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }
}
