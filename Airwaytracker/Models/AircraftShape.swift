//
//  AircraftShape.swift
//  Airwaytracker
//
//  Which aircraft picture a plane gets. Every shape has one file of pictures in
//  Resources/Models/AircraftSprites, drawn in Blender from the real plane's
//  dimensions (see tools/aircraft_sprites). The raw value is the file name.
//

import Foundation

/// The broad size groups the map filters use.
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

/// How far the map is zoomed in, as meters of ground per screen point.
enum PlaneMapZoom {
    /// Apple's map camera sees 30 degrees from top to bottom, so its distance
    /// gives the scale at the middle of the map, tilted or not. Snapped to
    /// steps of about 19%, so planes don't redraw on every frame of a pinch.
    static func metersPerPoint(cameraDistance: Double, viewHeight: Double) -> Double {
        guard cameraDistance.isFinite, cameraDistance > 0, viewHeight > 0 else { return 1 }
        let exact = 2 * tan(15 * Double.pi / 180) * cameraDistance / viewHeight
        return pow(2, (log2(exact) * 4).rounded() / 4)
    }

    /// Full size up to a county on screen, down to 60% for several states.
    static func scale(metersPerPoint: Double) -> Double {
        let near = 120.0, far = 700.0
        let amount = log(max(metersPerPoint, 0.01) / near) / log(far / near)
        return 1 - 0.4 * min(max(amount, 0), 1)
    }
}

enum AircraftShape: String, Hashable, CaseIterable, Identifiable {
    // Regional jets
    case e145, crj700, crj900, e175, e190
    // Single-aisle jets
    case a220, a320, a321, b737, b757, md80
    // Wide-body jets
    case b767, b777, b787, a330, a350, md11
    // Four engines
    case a340, b747, a380
    // Military and cargo
    case kc135, c17, c130
    // Propeller airliners
    case dash8, atr72, saab340
    // Business and private
    case bizjet
    case bizjetLarge = "bizjet_large"
    case turbopropSingle = "turboprop_single"
    case lightHigh = "light_high"
    case lightLow = "light_low"
    case helicopter, fighter

    var id: String { rawValue }

    /// Longest side of the real plane (length or wingspan) in meters.
    private var meters: Double {
        switch self {
        case .e145: return 29.9
        case .crj700: return 32.3
        case .crj900: return 36.2
        case .e175: return 31.7
        case .e190: return 37.5
        case .a220: return 38
        case .a320: return 37.6
        case .a321: return 44.5
        case .b737: return 39.5
        case .b757: return 47.3
        case .md80: return 45
        case .b767: return 54.9
        case .b777: return 70
        case .b787: return 60.1
        case .a330: return 62
        case .a350: return 66.8
        case .md11: return 60
        case .a340: return 66
        case .b747: return 70.7
        case .a380: return 79.8
        case .kc135: return 41.5
        case .c17: return 53
        case .c130: return 40.4
        case .dash8: return 32.8
        case .atr72: return 27.2
        case .saab340: return 21.4
        case .bizjet: return 17.5
        case .bizjetLarge: return 29.4
        case .turbopropSingle: return 16
        case .lightHigh: return 11
        case .lightLow: return 11.3
        case .helicopter: return 14.8
        case .fighter: return 19.4
        }
    }

    /// Size on the map compared to an A320. Real sizes, evened out so a
    /// Cessna can still be seen and an A380 doesn't cover its neighbors.
    var displayScale: Double {
        min(1.28, max(0.68, pow(meters / 38, 0.33)))
    }

    /// Width of the picture on the map, in points. Zoomed out it shrinks so
    /// planes don't cover each other and half the state; zoomed in on an
    /// airport it grows to the plane's true size, so it fits its gate and
    /// runway. `base` is the size of an A320 at a normal zoom.
    func mapSide(base: Double, metersPerPoint: Double) -> Double {
        let usual = base * displayScale * PlaneMapZoom.scale(metersPerPoint: metersPerPoint)
        // The plane fills 93% of its picture.
        let trueSize = meters / 0.93 / max(metersPerPoint, 0.01)
        return max(usual, min(trueSize, 170)).rounded()
    }

    var name: String {
        switch self {
        case .e145: return "Embraer 145"
        case .crj700: return "CRJ700"
        case .crj900: return "CRJ900"
        case .e175: return "Embraer 175"
        case .e190: return "Embraer 190"
        case .a220: return "Airbus A220"
        case .a320: return "Airbus A320"
        case .a321: return "Airbus A321"
        case .b737: return "Boeing 737"
        case .b757: return "Boeing 757"
        case .md80: return "MD-80 / 717"
        case .b767: return "Boeing 767"
        case .b777: return "Boeing 777"
        case .b787: return "Boeing 787"
        case .a330: return "Airbus A330"
        case .a350: return "Airbus A350"
        case .md11: return "MD-11 / DC-10"
        case .a340: return "Airbus A340"
        case .b747: return "Boeing 747"
        case .a380: return "Airbus A380"
        case .kc135: return "KC-135"
        case .c17: return "C-17"
        case .c130: return "C-130"
        case .dash8: return "Dash 8"
        case .atr72: return "ATR 72"
        case .saab340: return "Twin turboprop"
        case .bizjet: return "Business jet"
        case .bizjetLarge: return "Large business jet"
        case .turbopropSingle: return "Single turboprop"
        case .lightHigh: return "Cessna 172"
        case .lightLow: return "Low-wing light plane"
        case .helicopter: return "Helicopter"
        case .fighter: return "Fighter jet"
        }
    }

    var isMilitary: Bool {
        switch self {
        case .kc135, .c17, .c130, .fighter: return true
        default: return false
        }
    }

    /// The broad group the map filters use.
    var bodyStyle: AircraftBodyStyle {
        switch self {
        case .e175, .e190: return .regionalJet
        case .e145, .crj700, .crj900: return .tailEngineJet
        case .a220, .a320, .a321, .b737, .b757, .md80: return .narrowbody
        case .b767, .b777, .b787, .a330, .a350, .md11: return .widebody
        case .a340, .b747, .a380, .kc135, .c17: return .quadWidebody
        case .c130, .dash8, .atr72, .saab340: return .turboprop
        case .bizjet, .bizjetLarge, .fighter: return .bizjet
        case .turbopropSingle, .lightHigh, .lightLow, .helicopter: return .lightProp
        }
    }

    // MARK: - Picking a shape

    /// From the ICAO type code ("B738") if known, else words in the
    /// description ("BOEING 737-800"), else the ADS-B size category.
    static func resolve(typeCode: String?, typeDescription: String?, category: String? = nil) -> AircraftShape {
        if let shape = known(typeCode: typeCode, typeDescription: typeDescription) { return shape }

        switch (category ?? "").uppercased() {
        case "A1": return .lightLow
        case "A2": return .bizjet
        case "A4": return .b757
        case "A5": return .b777
        case "A6": return .fighter
        case "A7": return .helicopter
        default:   return .a320
        }
    }

    /// Only from the type code or description; nil when neither says enough.
    static func known(typeCode: String?, typeDescription: String?) -> AircraftShape? {
        let code = (typeCode ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let shape = codes[code] { return shape }
        // Longest match first, so "C25" (Citation) wins over "C2" (Cessna 2xx).
        for length in stride(from: min(3, code.count), through: 2, by: -1) {
            if let shape = codePrefixes[String(code.prefix(length))] { return shape }
        }

        let text = (typeDescription ?? "").uppercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        if !text.isEmpty, let match = words.first(where: { text.contains($0.0) }) {
            return match.1
        }

        return nil
    }

    private static let codes: [String: AircraftShape] = {
        let table: [(AircraftShape, String)] = [
            (.e145, "E135 E140 E145 E45X E35L ERJ ER3 ER4 ERD"),
            (.crj700, "CRJ CRJ1 CRJ2 CRJ5 CRJ7 CRJ550 CRJ700 CR2 CR5 CR7"),
            (.crj900, "CRJ9 CRJX CRJ900 CR9 CRK"),
            (.e175, "E170 E175 E75L E75S E70 E75 E7W SU95 A148 A158"),
            (.e190, "E190 E195 E290 E295 E90 E95 RJ70 RJ85 RJ1H B461 B462 B463 YK42"),
            (.a220, "BCS1 BCS3 221 223"),
            (.a320, "A318 A319 A320 A19N A20N 318 319 320 32A 32N 31N C919 A32S"),
            (.a321, "A321 A21N 321 32B 32Q 21N"),
            (.b737, "B37M B38M B39M B3XM 733 734 735 736 737 738 739 73G 73H 73J 73W 7M7 7M8 7M9 P8 E737 P1"),
            (.b757, "B752 B753 752 753 75W T204 T154"),
            (.md80, "MD81 MD82 MD83 MD87 MD88 MD90 B712 B721 B722 DC91 DC93 DC95 F70 F100 717 M80 M88 M90 AJ27 T134 YK40 BA11"),
            (.b767, "B762 B763 B764 762 763 764 76W E767"),
            (.b777, "772 773 77L 77W"),
            (.b787, "788 789 781"),
            (.a330, "A306 A30B A310 A3ST 332 333 338 339"),
            (.a350, "359 351"),
            (.md11, "MD11 DC10 L101"),
            (.a340, "A342 A343 A345 A346 IL96 343 346"),
            (.b747, "BLCF 744 748 74H 74Y"),
            (.a380, "A388 388"),
            (.kc135, "K35R K35E K35T C135 R135 B703 E3TF E3CF E3 E6 E8 DC86 DC87 B52 B52H R35R KE3 IL62 VC10 NIM"),
            (.c17, "C17 A124 A225 C5 C5M IL76 C141 C2 KC2 Y20 AN72 BER2"),
            (.c130, "C130 C30J A400 P3 AN12 L382 IL18 L188 AN22 AN70 Y8 Y9 ATLA E390"),
            (.dash8, "DH8A DH8B DH8C DH8D DH1 DH2 DH3 DH4 F50 F27 AN24 AN26"),
            (.atr72, "AT43 AT44 AT45 AT46 AT72 AT73 AT75 AT76 AT4 AT7 DHC6 DHC7 C212 CN35 C295 C27J D228 SH36 SH33 BN2T L410 AN32 A748 MA60 Y12 M28 SC7 AN28 AN38 CL2T CL2P CVLT E2 C2G AN30 G222 HS74"),
            (.saab340, "SF34 SB20 B190 JS31 JS32 JS41 SW2 SW3 SW4 E110 E120 D328 J328 BE20 B350 BE9L BE9T BE10 BE99 BE30 C425 C441 MU2 P180 AC90 PAY1 PAY2 PAY3 PAY4 C12 AC80 AC95 AC68 E121 F406 C408 U21 BE9 STAR TBM3 V1 V10 DC3T DC3 JS1 JS3 JS20"),
            (.bizjet, "E50P E55P BE40 PRM1 PC24 HDJT EA50 SF50 G150 G280 GALX ASTR FA10 FA20 FA50 H25A H25B H25C HA4T C500 C501 C510 C525 C526 C550 C551 C560 C56X C650 C680 C68A C750 WW24 MU30 SBR1 SBR2 C55B LJ23 L29B MU3 Q4 U2"),
            (.bizjetLarge, "GA5C GA6C GA7C GA8C FA6X FA7X FA8X F900 F2TH E545 E550 C700 CL60 CL64 GLEX GLF7"),
            (.turbopropSingle, "PC12 M600 P46T E1000 EPIC TEX2 PC21 PC7 PC9 AT8T AT6T K900 EVOT LNP4 M700 B36T AT5T AT3T AT50 SS2T A660 CRES P750 TUCA E314 G12T PZ3T KT1 TLEG E500 HURK"),
            (.lightHigh, "C208 KODI DHC2 DHC3 BL8 BL17 CH7A CH7B J3 PA18 PA22 PA12 C72R C77R C82R C82S C82T PC6T P68 BN2P AC50 HUSK K100 SM19 DH2T DH3T STLN PC6P"),
            (.lightLow, "C310 C303 C335 C340 C402 C404 C414 C421 AA1 AA5 S22T COL3 COL4 LNC2 LNC4 DV20 T6 T34P T34T TRIN TB20 TB10 GLAS RV3 G115 G120 F260 Z42 MF17 SIRA Q9 Q1 DRON BTB2 FFLO GLIM"),
            (.helicopter, "R22 R44 R66 B06 B06T B105 B47G B212 B222 B230 B407 B412 B427 B429 B430 B505 AS50 AS55 AS65 AS32 AS3B A109 A119 A139 A149 A169 A189 S61 S64 S65 S70 S76 S92 UH1 UH1Y H60 H64 H47 H46 H53 H53S H500 H160 H269 MD52 MD60 EXPL GAZL NH90 BK17 ALO2 ALO3 LAMA V22 EN28 EN48 G2CA MI8 MI2 MI24 MI26 MI28 MI17 EH10 LYNX KMAX B214 HUCO KA27 KA32 KA50 KA52 KA62 W3 WZ10 Z9 PUMA TIGR SURN EXEJ FH11 S58T S62 SCOU WASP H12T"),
            (.fighter, "F4 F5 F14 F15 F16 F18 F18H F18S F22 F35 A10 A4 AV8B T38 HAWK EUFI TOR RFAL GRIF MIR2 B1 L39 A37 T37 T45 M346 F104 AJET L29 T33 FOUG MRF1 JPRO MG15 MG17 MG19 MG21 MG23 MG25 MG29 MG31 M339 M345 F86 TS11 S211 VAMP CL41 HUNT SB39 SB37 SB35 SB05 L159 BT7 SATA STRK SU24 SU25 SU27 SU30 SU34 SU35 SU57 J10 J20 F117 T2 T50 IAR9 K8 VF35 MIR4 JAGR LTNG SNGY")
        ]
        var result: [String: AircraftShape] = [:]
        for (shape, list) in table {
            for code in list.split(separator: " ") { result[String(code)] = shape }
        }
        return result
    }()

    private static let codePrefixes: [String: AircraftShape] = [
        "B73": .b737, "B75": .b757, "B76": .b767, "B77": .b777, "B78": .b787, "B74": .b747,
        "A32": .a320, "A33": .a330, "A34": .a340, "A35": .a350, "A38": .a380,
        "MD8": .md80, "DC9": .md80, "CRJ": .crj900, "DH8": .dash8,
        "GLF": .bizjetLarge, "GL5": .bizjetLarge, "GL7": .bizjetLarge, "CL3": .bizjet,
        "LJ": .bizjet, "C25": .bizjet, "C5": .bizjet, "C6": .bizjet,
        "TBM": .turbopropSingle, "EC": .helicopter,
        "C1": .lightHigh, "C2": .lightHigh, "M7": .lightHigh,
        "PA": .lightLow, "P28": .lightLow, "P32": .lightLow, "SR2": .lightLow, "BE2": .lightLow,
        "BE3": .lightLow, "BE5": .lightLow, "BE6": .lightLow, "BE7": .lightLow, "BE8": .lightLow,
        "M20": .lightLow, "DA4": .lightLow, "DA2": .lightLow, "DA6": .lightLow, "RV": .lightLow
    ]

    /// Checked in order, so the more specific words come first. No spaces or dashes.
    private static let words: [(String, AircraftShape)] = [
        ("HELICOPTER", .helicopter), ("ROBINSON", .helicopter), ("SIKORSKY", .helicopter), ("EUROCOPTER", .helicopter),
        ("BLACKHAWK", .helicopter), ("KC135", .kc135), ("STRATOTANKER", .kc135), ("KC46", .b767), ("PEGASUS", .b767),
        ("GLOBEMASTER", .c17), ("GALAXY", .c17), ("HERCULES", .c130), ("C130", .c130),
        ("CRJ9", .crj900), ("CRJ10", .crj900), ("RJ900", .crj900), ("RJ1000", .crj900), ("CL6002D24", .crj900),
        ("REGIONALJET9", .crj900), ("REGIONALJET10", .crj900), ("CRJ", .crj700), ("REGIONALJET", .crj700), ("CL6002C10", .crj700), ("CL6002B19", .crj700),
        ("E145", .e145), ("ERJ145", .e145), ("EMB145", .e145), ("RJ145", .e145), ("RJ140", .e145), ("RJ135", .e145),
        ("ERJ135", .e145), ("ERJ140", .e145), ("EMBRAER145", .e145), ("EMBRAER135", .e145),
        ("E190", .e190), ("E195", .e190), ("ERJ190", .e190), ("ERJ195", .e190), ("EMBRAER190", .e190), ("EMBRAER195", .e190),
        ("PHENOM", .bizjet), ("PRAETOR", .bizjetLarge), ("LEGACY", .bizjetLarge),
        ("ERJ", .e175), ("E170", .e175), ("E175", .e175), ("EMBRAER17", .e175), ("EMBRAERRJ17", .e175),
        ("A220", .a220), ("CSERIES", .a220), ("BD500", .a220),
        ("A321", .a321), ("A320", .a320), ("A319", .a320), ("A318", .a320),
        ("A330", .a330), ("A300", .a330), ("A310", .a330), ("A350", .a350), ("A340", .a340), ("A380", .a380),
        ("737", .b737), ("747", .b747), ("757", .b757), ("767", .b767), ("777", .b777), ("787", .b787), ("717", .md80),
        ("MD11", .md11), ("DC10", .md11), ("MD8", .md80), ("MD9", .md80), ("DC9", .md80),
        ("DASH8", .dash8), ("DHC8", .dash8), ("Q400", .dash8), ("ATR", .atr72), ("TWINOTTER", .atr72),
        ("SAAB", .saab340), ("KINGAIR", .saab340), ("BEECH1900", .saab340), ("JETSTREAM", .saab340), ("METRO", .saab340),
        ("GULFSTREAM", .bizjetLarge), ("GLOBAL", .bizjetLarge), ("FALCON", .bizjetLarge), ("CHALLENGER", .bizjetLarge),
        ("CITATION", .bizjet), ("LEARJET", .bizjet), ("HAWKER", .bizjet), ("HONDAJET", .bizjet),
        ("PILATUS", .turbopropSingle), ("PC12", .turbopropSingle), ("TBM", .turbopropSingle),
        ("PIPER", .lightLow), ("CIRRUS", .lightLow), ("MOONEY", .lightLow), ("BONANZA", .lightLow), ("BEECH", .lightLow),
        ("DIAMOND", .lightLow), ("CESSNA", .lightHigh)
    ]
}
