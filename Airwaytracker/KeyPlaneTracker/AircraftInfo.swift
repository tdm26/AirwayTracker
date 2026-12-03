//
//  AircraftInfo.swift
//  Airwaytrack
//

import Foundation
import SwiftUI

struct AircraftInfo {
    let type: String
    let name: String
    let seats: String
    let wingspan: String
    let speed: String
    let engines: String
}

/// Lookup by aircraft type code
let AircraftTypeDatabase: [String: AircraftInfo] = [

    // MARK: — Embraer Regional Jets

    "E145": AircraftInfo(
        type: "E145",
        name: "Embraer ERJ-145",
        seats: "≈50 seats",
        wingspan: "66 ft (20.0 m)",
        speed: "515 mph cruise",
        engines: "2 × Rolls-Royce AE3007"
    ),

    "E170": AircraftInfo(
        type: "E170",
        name: "Embraer E-170",
        seats: "≈70 seats",
        wingspan: "85 ft (26.0 m)",
        speed: "540 mph cruise",
        engines: "2 × GE CF34-8E"
    ),

    "E175": AircraftInfo(
        type: "E175",
        name: "Embraer E-175",
        seats: "≈76–88 seats",
        wingspan: "85 ft (26.0 m)",
        speed: "545 mph cruise",
        engines: "2 × GE CF34-8E"
    ),

    "E190": AircraftInfo(
        type: "E190",
        name: "Embraer E-190",
        seats: "≈96–114 seats",
        wingspan: "94 ft (28.7 m)",
        speed: "541 mph cruise",
        engines: "2 × GE CF34-10E"
    ),

    "E195": AircraftInfo(
        type: "E195",
        name: "Embraer E-195",
        seats: "≈108–132 seats",
        wingspan: "94 ft (28.7 m)",
        speed: "541 mph cruise",
        engines: "2 × GE CF34-10E"
    ),

    // MARK: — CRJ Family

    "CRJ550": AircraftInfo(
        type: "CRJ550",
        name: "Bombardier CRJ-550",
        seats: "≈50 seats (premium config)",
        wingspan: "76 ft (23.2 m)",
        speed: "530 mph cruise",
        engines: "2 × GE CF34-8C1"
    ),

    "CRJ700": AircraftInfo(
        type: "CRJ700",
        name: "Bombardier CRJ-700",
        seats: "≈65–70 seats",
        wingspan: "76 ft (23.2 m)",
        speed: "544 mph cruise",
        engines: "2 × GE CF34-8C5"
    ),

    "CRJ900": AircraftInfo(
        type: "CRJ900",
        name: "Bombardier CRJ-900",
        seats: "≈76–90 seats",
        wingspan: "81 ft (24.7 m)",
        speed: "544 mph cruise",
        engines: "2 × GE CF34-8C5"
    ),

    // MARK: — Airbus Narrowbody

    "A220": AircraftInfo(
        type: "A220",
        name: "Airbus A220",
        seats: "≈100–150 seats",
        wingspan: "115 ft (35.1 m)",
        speed: "541 mph cruise",
        engines: "2 × Pratt & Whitney PW1500G"
    ),

    "A319": AircraftInfo(
        type: "A319",
        name: "Airbus A319",
        seats: "≈120–140 seats",
        wingspan: "111 ft (34.1 m)",
        speed: "541 mph cruise",
        engines: "2 × CFM56 / IAE V2500"
    ),

    "A320": AircraftInfo(
        type: "A320",
        name: "Airbus A320",
        seats: "≈150–180 seats",
        wingspan: "117 ft (35.8 m)",
        speed: "540 mph cruise",
        engines: "2 × CFM56 / IAE V2500"
    ),

    "A321": AircraftInfo(
        type: "A321",
        name: "Airbus A321",
        seats: "≈185–220 seats",
        wingspan: "117 ft (35.8 m)",
        speed: "540 mph cruise",
        engines: "2 × CFM56 / IAE V2500"
    ),

    // MARK: — Airbus Widebody

    "A330": AircraftInfo(
        type: "A330",
        name: "Airbus A330",
        seats: "≈250–300 seats",
        wingspan: "198 ft (60.3 m)",
        speed: "541 mph cruise",
        engines: "2 × Trent 700 / PW4000 / CF6"
    ),

    "A350": AircraftInfo(
        type: "A350",
        name: "Airbus A350",
        seats: "≈300–350 seats",
        wingspan: "212 ft (64.8 m)",
        speed: "561 mph cruise",
        engines: "2 × Rolls-Royce Trent XWB"
    ),

    // MARK: — Boeing Narrowbody

    "B737": AircraftInfo(
        type: "B737",
        name: "Boeing 737",
        seats: "≈130–190 seats",
        wingspan: "112–118 ft",
        speed: "530 mph cruise",
        engines: "2 × CFM56 / LEAP-1B"
    ),

    "B738": AircraftInfo(
        type: "B738",
        name: "Boeing 737-800",
        seats: "≈162–189 seats",
        wingspan: "117 ft",
        speed: "530 mph cruise",
        engines: "2 × CFM56-7B"
    ),

    "B39M": AircraftInfo(
        type: "B39M",
        name: "Boeing 737 MAX 9",
        seats: "≈178–220 seats",
        wingspan: "118 ft",
        speed: "530 mph cruise",
        engines: "2 × CFM LEAP-1B"
    ),

    // MARK: — Boeing Widebody

    "B767": AircraftInfo(
        type: "B767",
        name: "Boeing 767",
        seats: "≈210–269 seats",
        wingspan: "156 ft",
        speed: "530 mph cruise",
        engines: "2 × CF6 / PW4000 / RB211"
    ),

    "B777": AircraftInfo(
        type: "B777",
        name: "Boeing 777",
        seats: "≈300–396 seats",
        wingspan: "199 ft",
        speed: "561 mph cruise",
        engines: "2 × GE90 / Trent 800"
    ),

    "B787": AircraftInfo(
        type: "B787",
        name: "Boeing 787 Dreamliner",
        seats: "≈242–335 seats",
        wingspan: "197 ft",
        speed: "561 mph cruise",
        engines: "2 × GEnx / Trent 1000"
    ),

    // MARK: — Turboprops

    "AT76": AircraftInfo(
        type: "AT76",
        name: "ATR 72-600",
        seats: "≈68–78 seats",
        wingspan: "89 ft",
        speed: "318 mph cruise",
        engines: "2 × PW127M turboprops"
    ),

    "DH8D": AircraftInfo(
        type: "DH8D",
        name: "De Havilland Dash-8 Q400",
        seats: "≈78 seats",
        wingspan: "94 ft",
        speed: "414 mph cruise",
        engines: "2 × PW150A turboprops"
    )
]
// MARK: - Smart lookup

func resolveAircraftInfo(type raw: String?) -> AircraftInfo? {
    guard var t = raw?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines),
          !t.isEmpty else { return nil }

    // ---- exact match first ----
    if let info = AircraftTypeDatabase[t] {
        return info
    }

    // ---- strip common suffixes ----
    t = t
        .replacingOccurrences(of: "-", with: "")
        .replacingOccurrences(of: " ", with: "")
        .replacingOccurrences(of: "LR", with: "")
        .replacingOccurrences(of: "ER", with: "")
        .replacingOccurrences(of: "NG", with: "")
        .replacingOccurrences(of: "MAX", with: "")

    if let info = AircraftTypeDatabase[t] {
        return info
    }

    // ---- alias map ----
    let alias: [String: String] = [
        // Boeing 737 family
        "737": "B737",
        "7378": "B738",
        "737800": "B738",
        "B737800": "B738",

        // Airbus
        "A320200": "A320",
        "A321200": "A321",

        // Embraer
        "E75": "E175",
        "E170LR": "E170",
        "E175LR": "E175",

        // CRJ
        "CR9": "CRJ900",
        "RJ900": "CRJ900",
        "CR7": "CRJ700",
        "RJ700": "CRJ700"
    ]

    if let mapped = alias[t],
       let info = AircraftTypeDatabase[mapped] {
        return info
    }

    // ---- family fallback ----
    if t.contains("737"), let info = AircraftTypeDatabase["B737"] { return info }
    if t.contains("A320"), let info = AircraftTypeDatabase["A320"] { return info }
    if t.contains("A321"), let info = AircraftTypeDatabase["A321"] { return info }
    if t.contains("A319"), let info = AircraftTypeDatabase["A319"] { return info }

    if t.contains("E17"), let info = AircraftTypeDatabase["E175"] { return info }
    if t.contains("E19"), let info = AircraftTypeDatabase["E190"] { return info }

    if t.contains("CRJ9"), let info = AircraftTypeDatabase["CRJ900"] { return info }
    if t.contains("CRJ7"), let info = AircraftTypeDatabase["CRJ700"] { return info }

    return nil
}
