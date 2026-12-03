//
//  AircraftMapFilters.swift
//  Airwaytracker
//
//  Simple "which planes do I want to see" filters for the radar map:
//  where the plane is (on the ground, low, high) and what kind of plane
//  it is. Each one is a short list of plain choices, so anyone can use
//  it without knowing aviation terms.
//

import CoreLocation

/// Where the plane is: on the ground, low, or high. One list so the
/// choices can never contradict each other.
enum AircraftAltitudeFilter: String, CaseIterable, Identifiable {
    case all
    case inAir        // anything flying, hides parked and taxiing planes
    case onGround     // parked, taxiing, on the runway
    case low          // flying below 10,000 ft: taking off and landing
    case high         // flying at 10,000 ft and up: passing over

    var id: String { rawValue }

    static let splitFeet: Double = 10_000

    var title: String {
        switch self {
        case .all:      return "Everywhere"
        case .inAir:    return "In the air"
        case .onGround: return "On the ground"
        case .low:      return "Low: taking off & landing"
        case .high:     return "High: flying over"
        }
    }

    var shortTitle: String {
        switch self {
        case .all:      return "Everywhere"
        case .inAir:    return "In the air"
        case .onGround: return "On ground"
        case .low:      return "Low"
        case .high:     return "High"
        }
    }

    var systemImage: String {
        switch self {
        case .all:      return "globe.americas"
        case .inAir:    return "airplane"
        case .onGround: return "parkingsign.circle"
        case .low:      return "airplane.arrival"
        case .high:     return "cloud"
        }
    }

    func matches(_ aircraft: Aircraft, isOnGround: Bool) -> Bool {
        switch self {
        case .all:
            return true
        case .inAir:
            return !isOnGround
        case .onGround:
            return isOnGround
        case .low:
            guard !isOnGround, let feet = aircraft.altitudeFeet else { return false }
            return feet < Self.splitFeet
        case .high:
            guard !isOnGround, let feet = aircraft.altitudeFeet else { return false }
            return feet >= Self.splitFeet
        }
    }
}

/// What kind of plane it is, in everyday words.
enum AircraftKindFilter: String, CaseIterable, Identifiable {
    case all
    case airliners   // passenger and cargo jets, any size
    case bigJets     // twin-aisle and jumbo jets (777, 787, 747, A330…)
    case small       // turboprops, business jets, small private planes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:       return "All planes"
        case .airliners: return "Airline jets"
        case .bigJets:   return "Big jets only (777, 787, 747…)"
        case .small:     return "Small planes & props"
        }
    }

    var shortTitle: String {
        switch self {
        case .all:       return "All planes"
        case .airliners: return "Jets"
        case .bigJets:   return "Big jets"
        case .small:     return "Small"
        }
    }

    var systemImage: String {
        switch self {
        case .all:       return "airplane"
        case .airliners: return "airplane.circle"
        case .bigJets:   return "airplane.circle.fill"
        case .small:     return "fanblades"
        }
    }

    func matches(_ aircraft: Aircraft) -> Bool {
        switch self {
        case .all:
            return true
        case .airliners:
            switch aircraft.bodyStyle {
            case .regionalJet, .tailEngineJet, .narrowbody, .widebody, .quadWidebody: return true
            case .turboprop, .bizjet, .lightProp: return false
            }
        case .bigJets:
            switch aircraft.bodyStyle {
            case .widebody, .quadWidebody: return true
            default: return false
            }
        case .small:
            switch aircraft.bodyStyle {
            case .turboprop, .bizjet, .lightProp: return true
            default: return false
            }
        }
    }
}

/// Both map filters together. Kept as plain values so the map view can
/// store each one in AppStorage.
struct AircraftMapFilters: Equatable {
    var altitude: AircraftAltitudeFilter = .all
    var kind: AircraftKindFilter = .all

    static let `default` = AircraftMapFilters()

    var isDefault: Bool { self == .default }

    /// Text for the map chip: "Filters" when showing everything, otherwise
    /// what's on, like "Low" or "Low · Big jets".
    var chipText: String {
        switch (altitude, kind) {
        case (.all, .all): return "Filters"
        case (_, .all):    return altitude.shortTitle
        case (.all, _):    return kind.shortTitle
        default:           return "\(altitude.shortTitle) · \(kind.shortTitle)"
        }
    }

    func matches(_ aircraft: Aircraft, airport: CLLocationCoordinate2D) -> Bool {
        if kind != .all, !kind.matches(aircraft) { return false }
        guard altitude != .all else { return true }
        // Same ground rule the map badges use, so the planes shown as
        // "Parked", "Taxiing" or "On runway" are the ones counted as on the ground.
        let isOnGround = !AircraftMapPhase.resolve(for: aircraft, airport: airport).isAirborne
        return altitude.matches(aircraft, isOnGround: isOnGround)
    }
}
