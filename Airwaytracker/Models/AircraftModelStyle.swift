//
//  AircraftModelStyle.swift
//  Airwaytracker
//
//  Picks which 3D model and paint colors a plane on the map gets, from its
//  ICAO type code, ADS-B category and callsign. American E175, E145, CRJ700
//  and CRJ900s with a model file installed use that model (see
//  AircraftRenderAsset.swift); every other plane gets a generated
//  model of the right shape: regional jet, narrowbody, widebody, turboprop…
//

import UIKit

enum AircraftBodyStyle: String, Hashable, CaseIterable {
    case regionalJet      // E170/E175/E190: engines under the wings
    case tailEngineJet    // CRJ: engines on the tail, T-tail
    case narrowbody       // A320 family, 737, 757, A220
    case widebody         // 767, 777, 787, A330, A350
    case quadWidebody     // 747, A340, A380
    case turboprop        // Dash 8, ATR, Saab 340, Beech 1900
    case bizjet           // Citation, Challenger, Gulfstream
    case lightProp        // Cessna, Piper, Cirrus

    /// Relative size on the map, so a 777 reads bigger than a Cessna.
    var displayScale: CGFloat {
        switch self {
        case .lightProp:     return 0.64
        case .bizjet:        return 0.74
        case .turboprop:     return 0.84
        case .tailEngineJet: return 0.9
        case .regionalJet:   return 0.92
        case .narrowbody:    return 1.0
        case .widebody:      return 1.16
        case .quadWidebody:  return 1.24
        }
    }

    static func resolve(typeCode: String?, typeDescription: String?, category: String?) -> AircraftBodyStyle {
        let code = (typeCode ?? "").uppercased().trimmingCharacters(in: .whitespaces)
        let description = (typeDescription ?? "").uppercased()

        if let style = style(forTypeCode: code) {
            return style
        }

        if description.contains("EMBRAER") || description.contains("ERJ") { return .regionalJet }
        if description.contains("CRJ") || description.contains("CANADAIR REGIONAL") { return .tailEngineJet }
        if description.contains("DASH 8") || description.contains("ATR") || description.contains("SAAB") { return .turboprop }
        if description.contains("747") || description.contains("A380") || description.contains("A340") { return .quadWidebody }
        if description.contains("777") || description.contains("787") || description.contains("767")
            || description.contains("A330") || description.contains("A350") { return .widebody }
        if description.contains("737") || description.contains("757") || description.contains("A32")
            || description.contains("A31") || description.contains("A220") { return .narrowbody }
        if description.contains("CITATION") || description.contains("GULFSTREAM")
            || description.contains("CHALLENGER") || description.contains("LEARJET") { return .bizjet }
        if description.contains("CESSNA") || description.contains("PIPER") || description.contains("CIRRUS") { return .lightProp }

        // ADS-B emitter category: A1 light, A2 small, A3 large, A4 757, A5 heavy.
        switch (category ?? "").uppercased() {
        case "A1": return .lightProp
        case "A2": return .regionalJet
        case "A5": return .widebody
        default:   return .narrowbody
        }
    }

    private static func style(forTypeCode code: String) -> AircraftBodyStyle? {
        guard !code.isEmpty else { return nil }

        let exact: [String: AircraftBodyStyle] = [
            "E170": .regionalJet, "E75L": .regionalJet, "E75S": .regionalJet, "E175": .regionalJet,
            "E190": .regionalJet, "E195": .regionalJet, "E290": .regionalJet, "E295": .regionalJet,
            "E135": .tailEngineJet, "E145": .tailEngineJet, "E35L": .tailEngineJet,
            "BCS1": .narrowbody, "BCS3": .narrowbody, "B752": .narrowbody, "B753": .narrowbody,
            "A124": .quadWidebody, "A388": .quadWidebody,
            "DH8A": .turboprop, "DH8B": .turboprop, "DH8C": .turboprop, "DH8D": .turboprop,
            "AT43": .turboprop, "AT45": .turboprop, "AT72": .turboprop, "AT75": .turboprop, "AT76": .turboprop,
            "SF34": .turboprop, "B190": .turboprop, "JS31": .turboprop, "JS32": .turboprop, "C208": .lightProp,
            "PC12": .lightProp, "E55P": .bizjet, "E50P": .bizjet, "PC24": .bizjet, "F2TH": .bizjet,
            "FA7X": .bizjet, "FA8X": .bizjet, "H25B": .bizjet, "C68A": .bizjet, "C700": .bizjet
        ]
        if let style = exact[code] { return style }

        let prefixes: [(String, AircraftBodyStyle)] = [
            ("CRJ", .tailEngineJet),
            ("B74", .quadWidebody), ("A34", .quadWidebody),
            ("B76", .widebody), ("B77", .widebody), ("B78", .widebody),
            ("A30", .widebody), ("A31", .widebody), ("A33", .widebody), ("A35", .widebody),
            ("A318", .narrowbody), ("A319", .narrowbody), ("A32", .narrowbody), ("A19N", .narrowbody),
            ("A20N", .narrowbody), ("A21N", .narrowbody), ("B73", .narrowbody), ("B37M", .narrowbody), ("B38M", .narrowbody), ("B39M", .narrowbody), ("B3XM", .narrowbody),
            ("MD8", .narrowbody), ("MD9", .narrowbody), ("B71", .narrowbody),
            ("DH8", .turboprop), ("AT", .turboprop),
            ("CL3", .bizjet), ("CL6", .bizjet), ("GLF", .bizjet), ("GLEX", .bizjet), ("GL5", .bizjet),
            ("GL7", .bizjet), ("LJ", .bizjet), ("C25", .bizjet), ("C5", .bizjet), ("C6", .bizjet),
            ("C1", .lightProp), ("C2", .lightProp), ("PA", .lightProp), ("SR2", .lightProp),
            ("BE3", .lightProp), ("DA4", .lightProp), ("M20", .lightProp)
        ]
        // A318/A319 are narrowbodies even though "A31" alone would read as an A310.
        let ordered = prefixes.sorted { $0.0.count > $1.0.count }
        return ordered.first { code.hasPrefix($0.0) }?.1
    }
}

/// Plain RGB so the model description stays Hashable for the render cache.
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

    static func resolve(callsign: String?, operatorName: String?) -> AircraftLivery {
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
        if prefix.isEmpty || prefix.count < 3 {
            // Private / general aviation registrations (N12345).
            return AircraftLivery(body: AircraftPaint(0.97, 0.97, 0.97), tail: AircraftPaint(0.75, 0.20, 0.18), accent: AircraftPaint(0.55, 0.58, 0.62))
        }
        return .generic
    }
}

/// Everything that decides how a plane's 3D model looks, except its attitude.
struct AircraftModelDescriptor: Hashable {
    let style: AircraftBodyStyle
    let livery: AircraftLivery
    /// A bundled 3D model to use instead of the generated one.
    let asset: AircraftRenderAsset?
    /// Compass direction the bundled model's nose points before rotation.
    let assetNoseDegrees: Int
    /// Bundled model repainted plain white (easier to spot) instead of its own paint.
    let assetPlainPaint: Bool

    init(style: AircraftBodyStyle, livery: AircraftLivery, asset: AircraftRenderAsset? = nil) {
        self.style = style
        self.livery = livery
        self.asset = asset
        assetPlainPaint = asset?.prefersHighVisibilityMaterials ?? false
        if let asset {
            let calibration = asset.visualCalibration
            assetNoseDegrees = Int(AircraftHeadingResolver.normalizeDegrees(
                calibration.noseDirectionAtZeroDegrees - calibration.extraYawCorrectionDegrees
            ).rounded())
        } else {
            assetNoseDegrees = 0
        }
    }
}

extension Aircraft {
    var bodyStyle: AircraftBodyStyle {
        AircraftBodyStyle.resolve(typeCode: typeCode, typeDescription: typeDescription, category: category)
    }

    var modelDescriptor: AircraftModelDescriptor {
        AircraftModelDescriptor(
            style: bodyStyle,
            livery: AircraftLivery.resolve(callsign: callsign, operatorName: operatorName),
            asset: renderAsset
        )
    }
}
