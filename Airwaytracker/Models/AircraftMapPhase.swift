//
//  AircraftMapPhase.swift
//  Airwaytracker
//
//  The flight phase each plane on the radar map is in, worked out from its
//  live altitude, vertical rate, speed and distance to the selected airport.
//  Arrival phases line up with ArrivalStage so the map, flight cards and
//  Live Activity use the same words and colors.
//

import CoreLocation
import SwiftUI

enum AircraftMapPhase: String, CaseIterable, Hashable {
    case parked
    case taxiing
    case onRunway
    case takeoff
    case climbing
    case cruising
    case descending
    case approaching
    case finalApproach
    case landed

    var title: String {
        switch self {
        case .parked:        return "Parked"
        case .taxiing:       return "Taxiing"
        case .onRunway:      return "On runway"
        case .takeoff:       return "Takeoff"
        case .climbing:      return "Climbing"
        case .cruising:      return "Cruising"
        case .descending:    return "Descending"
        case .approaching:   return ArrivalStage.approaching.title
        case .finalApproach: return ArrivalStage.finalApproach.title
        case .landed:        return ArrivalStage.landed.title
        }
    }

    var symbol: String {
        switch self {
        case .parked:        return "parkingsign.circle.fill"
        case .taxiing:       return ArrivalStage.taxiing.symbol
        case .onRunway:      return "road.lanes"
        case .takeoff:       return "airplane.departure"
        case .climbing:      return "arrow.up.right"
        case .cruising:      return "airplane"
        case .descending:    return "arrow.down.right"
        case .approaching:   return ArrivalStage.approaching.symbol
        case .finalApproach: return ArrivalStage.finalApproach.symbol
        case .landed:        return ArrivalStage.landed.symbol
        }
    }

    /// Same palette as the ramp arrival colors on the flight cards.
    var color: Color {
        switch self {
        case .parked:        return .gray
        case .taxiing:       return .green
        case .onRunway:      return .mint
        case .takeoff:       return .teal
        case .climbing:      return .cyan
        case .cruising:      return .blue
        case .descending:    return .indigo
        case .approaching:   return .orange
        case .finalApproach: return .red
        case .landed:        return .green
        }
    }

    /// Landing gear is drawn down in these phases.
    var gearDown: Bool {
        switch self {
        case .parked, .taxiing, .onRunway, .takeoff, .finalApproach, .landed:
            return true
        case .climbing, .cruising, .descending, .approaching:
            return false
        }
    }

    var isAirborne: Bool {
        switch self {
        case .parked, .taxiing, .onRunway, .landed:
            return false
        default:
            return true
        }
    }

    /// The matching ramp arrival stage, when this phase is part of an arrival.
    var arrivalStage: ArrivalStage? {
        switch self {
        case .approaching:   return .approaching
        case .finalApproach: return .finalApproach
        case .landed:        return .landed
        case .taxiing:       return .taxiing
        case .parked:        return .atGate
        case .cruising, .descending: return .enroute
        case .onRunway, .takeoff, .climbing: return nil
        }
    }

    static func resolve(
        for aircraft: Aircraft,
        airport: CLLocationCoordinate2D
    ) -> AircraftMapPhase {
        let speed = aircraft.speedKnots ?? 0
        let verticalRate = aircraft.verticalRateFPM ?? 0
        let distanceNM = CLLocation(latitude: aircraft.coordinate.latitude, longitude: aircraft.coordinate.longitude)
            .distance(from: CLLocation(latitude: airport.latitude, longitude: airport.longitude)) / 1852

        // Feeds report "ground" as a missing altitude; some send 0.
        let isOnGround: Bool
        if let reported = aircraft.isOnGround {
            isOnGround = reported
        } else if let altitude = aircraft.altitudeFeet {
            isOnGround = altitude < 50 || (altitude < 400 && speed < 40)
        } else {
            isOnGround = speed < 200
        }

        if isOnGround {
            if speed < 3 { return .parked }
            if speed < 45 { return .taxiing }
            if verticalRate > 150 { return .takeoff }
            // Fast on the ground: takeoff roll or landing rollout. Without the
            // previous positions we can't tell which, so say where it is.
            return .onRunway
        }

        let altitude = aircraft.altitudeFeet ?? 0

        if verticalRate > 300 {
            return (altitude < 3_000 && distanceNM < 8) ? .takeoff : .climbing
        }

        if distanceNM <= 6, altitude < 2_500, verticalRate < 100 {
            return .finalApproach
        }

        if distanceNM <= 10, altitude < 5_000, verticalRate <= 300 {
            return .approaching
        }

        if distanceNM <= 30, altitude < 12_000, verticalRate < -200 {
            return .approaching
        }

        if verticalRate < -300 {
            return .descending
        }

        return .cruising
    }
}

extension Aircraft {
    /// `altitude` is stored in meters; the phase rules and labels use feet.
    var altitudeFeet: Double? {
        altitude.map { $0 / 0.3048 }
    }

    /// "FL350" at flight levels, "4,500 ft" below, nil on the ground.
    var altitudeLabel: String? {
        guard let altitude = altitudeFeet, altitude >= 50 else { return nil }
        // Units from Settings (feet show flight levels up high).
        return Units.altitude(feet: altitude, flightLevels: true, roundTo100: true)
    }
}

extension Aircraft {
    var shape: AircraftShape {
        AircraftShape.resolve(typeCode: typeCode, typeDescription: typeDescription, category: category)
    }

    var estimatedPitchDegrees: Double {
        guard
            let verticalRateFPM,
            let speedKnots,
            speedKnots > 20
        else {
            return 0
        }

        let verticalSpeedFeetPerSecond = verticalRateFPM / 60.0
        let groundSpeedFeetPerSecond = speedKnots * 1.68781
        let pitchRadians = atan(verticalSpeedFeetPerSecond / groundSpeedFeetPerSecond)
        let pitchDegrees = pitchRadians * 180.0 / .pi

        return max(-15, min(15, pitchDegrees))
    }

    var estimatedRollDegrees: Double {
        guard let headingChangeDegreesPerSecond else { return 0 }

        let roll = headingChangeDegreesPerSecond * 6.0
        return max(-25, min(25, roll))
    }
}

extension Aircraft {
    var bodyStyle: AircraftBodyStyle {
        shape.bodyStyle
    }

    var modelDescriptor: AircraftModelDescriptor {
        let shape = self.shape
        return AircraftModelDescriptor(
            shape: shape,
            livery: AircraftLivery.resolve(
                callsign: RegionalPartners.shared.airline(callsign: callsign) ?? callsign,
                operatorName: operatorName,
                shape: shape
            )
        )
    }
}
