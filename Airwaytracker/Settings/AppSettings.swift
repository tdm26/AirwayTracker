//
//  AppSettings.swift
//  Airwaytracker
//
//  One place for every user setting: the storage keys, the home airport,
//  and the units used to show altitude, speed, distance and temperature.
//  Views read these with @AppStorage(SettingsKeys.x) so they update live.
//

import Foundation
import CoreLocation

// MARK: - Keys

enum SettingsKeys {
    // Onboarding
    static let onboardingCompleted = "onboarding.completed.v1"

    // Home airport
    static let homeAirportCode = "settings.homeAirport.code"
    static let homeAirportName = "settings.homeAirport.name"
    static let homeAirportCity = "settings.homeAirport.city"
    static let homeAirportState = "settings.homeAirport.state"
    static let homeAirportLatitude = "settings.homeAirport.latitude"
    static let homeAirportLongitude = "settings.homeAirport.longitude"

    // Units
    static let altitudeUnit = "units.altitude"
    static let speedUnit = "units.speed"
    static let distanceUnit = "units.distance"
    static let temperatureUnit = "units.temperature"

    // Alerts (these keys were already used by the alert code, so existing
    // choices carry over)
    static let flightAlertsEnabled = "flightAlerts.enabled"
    static let emergencyAlertsEnabled = "radar.emergencyAlertsEnabled"

    // Appearance / weather (already used before Settings was rebuilt)
    static let darkMode = "darkMode"
    static let useAviationWeather = "useAviationWeather"

    // Privacy
    static let crashReportsEnabled = "privacy.crashReportsEnabled"
}

// MARK: - Home airport

/// The airport the app opens to: the map centers on it and the Home weather
/// card shows its conditions. The departures/arrivals board is still Bangor.
struct HomeAirport: Equatable {
    var code: String
    var name: String
    var city: String
    var state: String
    var latitude: Double
    var longitude: Double

    static let bangor = HomeAirport(
        code: "BGR",
        name: "Bangor International Airport",
        city: "Bangor",
        state: "ME",
        latitude: 44.8074,
        longitude: -68.8281
    )

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var subtitle: String {
        [city, state].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// ICAO id used for the METAR weather report: "BGR" -> "KBGR".
    /// Four-letter codes are used as-is.
    var weatherStationID: String {
        let upper = code.uppercased()
        if upper.count == 4 { return upper }
        if upper.count == 3, upper.allSatisfy(\.isLetter) { return "K" + upper }
        return "KBGR"
    }

    /// The saved home airport, or Bangor if none was picked yet.
    static var current: HomeAirport {
        let d = UserDefaults.standard
        guard let code = d.string(forKey: SettingsKeys.homeAirportCode), !code.isEmpty else {
            return .bangor
        }
        let lat = d.object(forKey: SettingsKeys.homeAirportLatitude) as? Double ?? bangor.latitude
        let lon = d.object(forKey: SettingsKeys.homeAirportLongitude) as? Double ?? bangor.longitude
        return HomeAirport(
            code: code,
            name: d.string(forKey: SettingsKeys.homeAirportName) ?? code,
            city: d.string(forKey: SettingsKeys.homeAirportCity) ?? "",
            state: d.string(forKey: SettingsKeys.homeAirportState) ?? "",
            latitude: lat,
            longitude: lon
        )
    }

    /// Saves this as the home airport, and points the live map at it so the
    /// map opens there next time.
    func save() {
        let d = UserDefaults.standard
        d.set(code, forKey: SettingsKeys.homeAirportCode)
        d.set(name, forKey: SettingsKeys.homeAirportName)
        d.set(city, forKey: SettingsKeys.homeAirportCity)
        d.set(state, forKey: SettingsKeys.homeAirportState)
        d.set(latitude, forKey: SettingsKeys.homeAirportLatitude)
        d.set(longitude, forKey: SettingsKeys.homeAirportLongitude)

        // Same keys the map uses to remember its airport.
        d.set(code, forKey: "tracker.selectedAirportCode")
        d.set(name, forKey: "tracker.selectedAirportName")
        d.set(city, forKey: "tracker.selectedAirportCity")
        d.set(state, forKey: "tracker.selectedAirportState")
        d.set(latitude, forKey: "tracker.selectedAirportLatitude")
        d.set(longitude, forKey: "tracker.selectedAirportLongitude")

        // Weather follows the home airport.
        Task { @MainActor in
            await WeatherService.shared.refresh(force: true)
        }
    }
}

extension HomeAirport {
    init(_ airport: RadarAirport) {
        self.init(
            code: airport.displayCode,
            name: airport.name,
            city: airport.city,
            state: airport.state,
            latitude: airport.latitude,
            longitude: airport.longitude
        )
    }
}

// MARK: - Units

enum AltitudeUnit: String, CaseIterable, Identifiable {
    case feet, meters
    var id: String { rawValue }
    var label: String { self == .feet ? "Feet (ft)" : "Meters (m)" }
}

enum SpeedUnit: String, CaseIterable, Identifiable {
    case knots, mph, kmh
    var id: String { rawValue }
    var label: String {
        switch self {
        case .knots: return "Knots (kt)"
        case .mph: return "Miles per hour (mph)"
        case .kmh: return "Kilometers per hour (km/h)"
        }
    }
}

enum DistanceUnit: String, CaseIterable, Identifiable {
    case nauticalMiles, miles, kilometers
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nauticalMiles: return "Nautical miles (nm)"
        case .miles: return "Miles (mi)"
        case .kilometers: return "Kilometers (km)"
        }
    }
}

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case fahrenheit, celsius
    var id: String { rawValue }
    var label: String { self == .fahrenheit ? "Fahrenheit (°F)" : "Celsius (°C)" }
}

/// Formats numbers in the units picked in Settings. Defaults match what the
/// app always showed: feet, knots, nautical miles, °F.
enum Units {
    static var altitudeUnit: AltitudeUnit {
        AltitudeUnit(rawValue: UserDefaults.standard.string(forKey: SettingsKeys.altitudeUnit) ?? "") ?? .feet
    }
    static var speedUnit: SpeedUnit {
        SpeedUnit(rawValue: UserDefaults.standard.string(forKey: SettingsKeys.speedUnit) ?? "") ?? .knots
    }
    static var distanceUnit: DistanceUnit {
        DistanceUnit(rawValue: UserDefaults.standard.string(forKey: SettingsKeys.distanceUnit) ?? "") ?? .nauticalMiles
    }
    static var temperatureUnit: TemperatureUnit {
        TemperatureUnit(rawValue: UserDefaults.standard.string(forKey: SettingsKeys.temperatureUnit) ?? "") ?? .fahrenheit
    }

    /// "4,500 ft" / "1,372 m". With `flightLevels`, 18,000 ft and up shows
    /// as "FL350" when the unit is feet, like pilots and ATC say it.
    /// `roundTo` rounds feet to the nearest 100 like the map labels.
    static func altitude(feet: Double, flightLevels: Bool = false, roundTo100: Bool = false) -> String {
        switch altitudeUnit {
        case .feet:
            if flightLevels, feet >= 18_000 {
                return "FL\(Int((feet / 100).rounded()))"
            }
            let value = roundTo100 ? Int((feet / 100).rounded()) * 100 : Int(feet.rounded())
            return "\(value.formatted(.number)) ft"
        case .meters:
            let meters = feet * 0.3048
            let value = roundTo100 ? Int((meters / 10).rounded()) * 10 : Int(meters.rounded())
            return "\(value.formatted(.number)) m"
        }
    }

    /// "420 kt" / "483 mph" / "778 km/h".
    static func speed(knots: Double) -> String {
        switch speedUnit {
        case .knots: return "\(Int(knots.rounded())) kt"
        case .mph: return "\(Int((knots * 1.15078).rounded())) mph"
        case .kmh: return "\(Int((knots * 1.852).rounded())) km/h"
        }
    }

    /// "12.4 nm" / "14.3 mi" / "23.0 km". One decimal under 10, whole
    /// numbers above.
    static func distance(meters: Double) -> String {
        let value: Double
        let suffix: String
        switch distanceUnit {
        case .nauticalMiles: value = meters / 1852; suffix = "nm"
        case .miles: value = meters / 1609.344; suffix = "mi"
        case .kilometers: value = meters / 1000; suffix = "km"
        }
        return value < 10
            ? String(format: "%.1f %@", value, suffix)
            : "\(Int(value.rounded()).formatted(.number)) \(suffix)"
    }

    static func distance(nauticalMiles: Double) -> String {
        distance(meters: nauticalMiles * 1852)
    }

    /// "41°" in the chosen scale. Pass `showScale` for "41°F".
    static func temperature(celsius: Double, showScale: Bool = false) -> String {
        let value = temperatureUnit == .celsius ? celsius : celsius * 9 / 5 + 32
        let scale = showScale ? (temperatureUnit == .celsius ? "C" : "F") : ""
        return "\(Int(value.rounded()))°\(scale)"
    }

    static func temperature(fahrenheit: Double, showScale: Bool = false) -> String {
        temperature(celsius: (fahrenheit - 32) * 5 / 9, showScale: showScale)
    }

    /// METAR visibility is in statute miles, as text like "10+" or "1.5".
    /// Shown in km when distance is set to kilometers, otherwise miles.
    static func visibility(statuteMiles text: String) -> String {
        guard distanceUnit == .kilometers else { return "\(text) mi" }
        let plus = text.contains("+") ? "+" : ""
        let number = Double(text.trimmingCharacters(in: CharacterSet(charactersIn: "+ "))) ?? 0
        guard number > 0 else { return "\(text) mi" }
        let km = number * 1.609344
        return km < 10 ? String(format: "%.1f%@ km", km, plus) : "\(Int(km.rounded()))\(plus) km"
    }
}
