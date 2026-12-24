//
//  AircraftModelStyle.swift
//  Airwaytracker
//
//  The paint colors a plane's picture gets, from its callsign and operator, and
//  the broad size groups the map filters use. Which picture is used is decided
//  in AircraftShape.swift.
//

import UIKit

enum AircraftBodyStyle: String, Hashable, CaseIterable {
    case regionalJet      // E170/E175/E190: engines under the wings
    case tailEngineJet    // CRJ, E145: engines on the tail
    case narrowbody       // A320 family, 737, 757, A220
    case widebody         // 767, 777, 787, A330, A350
    case quadWidebody     // 747, A340, A380 and other big four-engine jets
    case turboprop        // Dash 8, ATR, Saab 340, Beech 1900, C-130
    case bizjet           // Citation, Challenger, Gulfstream, fighters
    case lightProp        // Cessna, Piper, Cirrus, helicopters
}

/// Plain RGB so the description stays Hashable for the render cache.
struct AircraftPaint: Hashable {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    init(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
}

/// Generic airline color scheme: body, tail fin, engines and accents.
/// Colors only, no logos.
struct AircraftLivery: Hashable {
    let body: AircraftPaint
    let tail: AircraftPaint
    let accent: AircraftPaint

    static let generic = AircraftLivery(
        body: AircraftPaint(0.95, 0.95, 0.96),
        tail: AircraftPaint(0.45, 0.50, 0.58),
        accent: AircraftPaint(0.62, 0.65, 0.70)
    )

    static let military = AircraftLivery(
        body: AircraftPaint(0.62, 0.65, 0.68),
        tail: AircraftPaint(0.52, 0.55, 0.59),
        accent: AircraftPaint(0.56, 0.59, 0.63)
    )

    static func resolve(callsign: String?, operatorName: String?, shape: AircraftShape? = nil) -> AircraftLivery {
        let callsignText = normalizedCallsign(callsign) ?? ""
        let prefix = String(callsignText.prefix { $0.isLetter })
        let operatorText = operatorName?.uppercased() ?? ""

        func matches(_ prefixes: [String], _ keywords: [String]) -> Bool {
            prefixes.contains(prefix) || keywords.contains { operatorText.contains($0) }
        }

        if matches(["AAL", "ENY", "PDT", "JIA", "PSA"], ["AMERICAN", "ENVOY", "PIEDMONT", "PSA AIRLINES"]) {
            return AircraftLivery(body: AircraftPaint(0.80, 0.82, 0.85), tail: AircraftPaint(0.04, 0.22, 0.52), accent: AircraftPaint(0.78, 0.10, 0.17))
        }
        if matches(["DAL", "EDV"], ["DELTA", "ENDEAVOR"]) {
            return AircraftLivery(body: AircraftPaint(0.97, 0.97, 0.98), tail: AircraftPaint(0.70, 0.08, 0.16), accent: AircraftPaint(0.05, 0.12, 0.33))
        }
        if matches(["UAL", "GJS", "ASH"], ["UNITED", "GOJET", "MESA"]) {
            return AircraftLivery(body: AircraftPaint(0.96, 0.96, 0.97), tail: AircraftPaint(0.02, 0.17, 0.42), accent: AircraftPaint(0.10, 0.36, 0.72))
        }
        if matches(["SWA"], ["SOUTHWEST"]) {
            return AircraftLivery(body: AircraftPaint(0.93, 0.93, 0.95), tail: AircraftPaint(0.17, 0.25, 0.60), accent: AircraftPaint(0.93, 0.70, 0.10))
        }
        if matches(["JBU"], ["JETBLUE"]) {
            return AircraftLivery(body: AircraftPaint(0.95, 0.95, 0.97), tail: AircraftPaint(0.05, 0.18, 0.48), accent: AircraftPaint(0.30, 0.55, 0.85))
        }
        if matches(["ASA", "QXE"], ["ALASKA", "HORIZON"]) {
            return AircraftLivery(body: AircraftPaint(0.96, 0.96, 0.97), tail: AircraftPaint(0.02, 0.17, 0.34), accent: AircraftPaint(0.20, 0.60, 0.55))
        }
        if matches(["NKS"], ["SPIRIT"]) {
            return AircraftLivery(body: AircraftPaint(0.98, 0.86, 0.10), tail: AircraftPaint(0.98, 0.86, 0.10), accent: AircraftPaint(0.15, 0.15, 0.15))
        }
        if matches(["FFT"], ["FRONTIER"]) {
            return AircraftLivery(body: AircraftPaint(0.96, 0.96, 0.97), tail: AircraftPaint(0.10, 0.45, 0.25), accent: AircraftPaint(0.10, 0.45, 0.25))
        }
        if matches(["FDX"], ["FEDEX", "FEDERAL EXPRESS"]) {
            return AircraftLivery(body: AircraftPaint(0.97, 0.97, 0.98), tail: AircraftPaint(0.30, 0.10, 0.50), accent: AircraftPaint(0.95, 0.40, 0.05))
        }
        if matches(["UPS"], ["UNITED PARCEL"]) {
            return AircraftLivery(body: AircraftPaint(0.45, 0.32, 0.22), tail: AircraftPaint(0.40, 0.27, 0.18), accent: AircraftPaint(0.95, 0.72, 0.15))
        }
        if matches(["ACA", "JZA", "ROU"], ["AIR CANADA", "JAZZ"]) {
            return AircraftLivery(body: AircraftPaint(0.96, 0.96, 0.97), tail: AircraftPaint(0.10, 0.10, 0.12), accent: AircraftPaint(0.80, 0.10, 0.15))
        }
        if matches(["AAY"], ["ALLEGIANT"]) {
            return AircraftLivery(body: AircraftPaint(0.97, 0.97, 0.98), tail: AircraftPaint(0.04, 0.30, 0.62), accent: AircraftPaint(0.98, 0.62, 0.10))
        }
        if matches(["MXY"], ["BREEZE"]) {
            return AircraftLivery(body: AircraftPaint(0.90, 0.95, 0.98), tail: AircraftPaint(0.07, 0.24, 0.47), accent: AircraftPaint(0.35, 0.72, 0.90))
        }
        if matches(["DLH", "GEC"], ["LUFTHANSA"]) {
            return AircraftLivery(body: AircraftPaint(0.96, 0.96, 0.97), tail: AircraftPaint(0.03, 0.09, 0.26), accent: AircraftPaint(0.80, 0.82, 0.85))
        }
        if matches(["BAW"], ["BRITISH AIRWAYS"]) {
            return AircraftLivery(body: AircraftPaint(0.96, 0.96, 0.97), tail: AircraftPaint(0.05, 0.14, 0.38), accent: AircraftPaint(0.78, 0.10, 0.18))
        }
        if matches(["AFR"], ["AIR FRANCE"]) {
            return AircraftLivery(body: AircraftPaint(0.97, 0.97, 0.98), tail: AircraftPaint(0.05, 0.12, 0.38), accent: AircraftPaint(0.85, 0.12, 0.18))
        }
        if matches(["KLM"], ["KLM"]) {
            return AircraftLivery(body: AircraftPaint(0.36, 0.70, 0.90), tail: AircraftPaint(0.95, 0.96, 0.98), accent: AircraftPaint(0.05, 0.20, 0.45))
        }
        if shape?.isMilitary == true || ["RCH", "CNV", "MAINE", "BOLT", "PACK", "JAKE", "SPAR"].contains(prefix) {
            return .military
        }
        if prefix.isEmpty || prefix.count < 3 {
            // Private / general aviation registrations (N12345).
            return AircraftLivery(body: AircraftPaint(0.97, 0.97, 0.97), tail: AircraftPaint(0.75, 0.20, 0.18), accent: AircraftPaint(0.55, 0.58, 0.62))
        }
        return .generic
    }
}

/// Everything that decides how a plane's picture looks, except its attitude.
struct AircraftModelDescriptor: Hashable {
    let shape: AircraftShape
    let livery: AircraftLivery
}

extension Aircraft {
    var bodyStyle: AircraftBodyStyle {
        shape.bodyStyle
    }

    var modelDescriptor: AircraftModelDescriptor {
        let shape = self.shape
        return AircraftModelDescriptor(
            shape: shape,
            livery: AircraftLivery.resolve(callsign: callsign, operatorName: operatorName, shape: shape)
        )
    }
}
