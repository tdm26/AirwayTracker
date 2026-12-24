//
//  AircraftModelStyle.swift
//  Airwaytracker
//
//  The paint colors a plane's picture gets, from its callsign and operator.
//  Which picture is used is decided in AircraftShape.swift.
//

import UIKit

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

    /// From a flight number as passengers see it, like "AA 5835".
    static func resolve(flightNumber: String) -> AircraftLivery {
        let icao = [
            "AA": "AAL", "DL": "DAL", "UA": "UAL", "WN": "SWA", "B6": "JBU", "AS": "ASA", "NK": "NKS", "F9": "FFT",
            "FX": "FDX", "5X": "UPS", "AC": "ACA", "G4": "AAY", "MX": "MXY", "LH": "DLH", "BA": "BAW", "AF": "AFR", "KL": "KLM"
        ][String(flightNumber.uppercased().prefix(2))]
        guard let icao else { return .generic }
        return resolve(callsign: icao, operatorName: nil)
    }

    static func resolve(callsign: String?, operatorName: String?, shape: AircraftShape? = nil) -> AircraftLivery {
        let callsignText = (callsign ?? "").uppercased().filter { !$0.isWhitespace }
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
        if matches(["UAL", "GJS", "ASH", "UCA"], ["UNITED AIR", "UNITED EXPRESS", "GOJET", "MESA AIR", "COMMUTEAIR"]) {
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
        if let livery = more[prefix] ?? moreNames.first(where: { operatorText.contains($0.0) }).flatMap({ more[$0.1] }) {
            return livery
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

    /// More airlines seen over the North Atlantic and the Northeast, by ICAO
    /// code: body, tail and accent colors.
    private static let more: [String: AircraftLivery] = {
        let table: [(String, [CGFloat])] = [
            ("VIR", [0.97, 0.97, 0.98, 0.80, 0.05, 0.15, 0.45, 0.10, 0.35]), // Virgin Atlantic
            ("EIN EUK", [0.96, 0.97, 0.97, 0.00, 0.42, 0.38, 0.30, 0.70, 0.35]), // Aer Lingus
            ("ICE", [0.97, 0.97, 0.98, 0.02, 0.11, 0.38, 0.95, 0.75, 0.10]), // Icelandair
            ("SAS", [0.95, 0.95, 0.96, 0.05, 0.12, 0.42, 0.55, 0.60, 0.75]), // SAS
            ("SWR", [0.97, 0.97, 0.97, 0.82, 0.06, 0.12, 0.82, 0.06, 0.12]), // Swiss
            ("AUA", [0.97, 0.97, 0.97, 0.82, 0.08, 0.12, 0.82, 0.08, 0.12]), // Austrian
            ("IBE IBS", [0.96, 0.96, 0.97, 0.80, 0.10, 0.12, 0.96, 0.70, 0.10]), // Iberia
            ("TAP", [0.97, 0.97, 0.97, 0.05, 0.50, 0.25, 0.85, 0.12, 0.12]), // TAP
            ("ITY", [0.10, 0.35, 0.68, 0.08, 0.28, 0.58, 0.90, 0.92, 0.95]), // ITA
            ("LOT", [0.96, 0.96, 0.97, 0.05, 0.15, 0.40, 0.65, 0.55, 0.25]), // LOT
            ("FIN", [0.97, 0.97, 0.98, 0.05, 0.10, 0.40, 0.75, 0.78, 0.84]), // Finnair
            ("BEL", [0.97, 0.97, 0.98, 0.10, 0.15, 0.38, 0.80, 0.15, 0.20]), // Brussels
            ("CFG", [0.97, 0.96, 0.90, 0.93, 0.72, 0.15, 0.93, 0.72, 0.15]), // Condor
            ("THY", [0.95, 0.95, 0.96, 0.80, 0.05, 0.12, 0.80, 0.05, 0.12]), // Turkish
            ("UAE", [0.97, 0.97, 0.97, 0.78, 0.08, 0.12, 0.10, 0.48, 0.25]), // Emirates
            ("QTR", [0.82, 0.83, 0.85, 0.38, 0.05, 0.20, 0.55, 0.55, 0.58]), // Qatar
            ("ETD", [0.93, 0.89, 0.80, 0.65, 0.48, 0.22, 0.72, 0.58, 0.32]), // Etihad
            ("SVA", [0.94, 0.93, 0.90, 0.05, 0.25, 0.20, 0.70, 0.58, 0.30]), // Saudia
            ("AIC", [0.97, 0.95, 0.92, 0.70, 0.08, 0.18, 0.72, 0.55, 0.25]), // Air India
            ("ELY", [0.97, 0.97, 0.98, 0.05, 0.20, 0.55, 0.30, 0.55, 0.85]), // El Al
            ("RAM", [0.97, 0.97, 0.97, 0.75, 0.08, 0.15, 0.05, 0.45, 0.25]), // Royal Air Maroc
            ("ETH", [0.96, 0.96, 0.96, 0.10, 0.45, 0.22, 0.92, 0.75, 0.10]), // Ethiopian
            ("NBT UBT", [0.96, 0.96, 0.97, 0.75, 0.10, 0.18, 0.05, 0.13, 0.35]), // Norse
            ("WJA WEN", [0.97, 0.97, 0.97, 0.03, 0.28, 0.42, 0.00, 0.62, 0.62]), // WestJet
            ("TSC", [0.97, 0.97, 0.98, 0.05, 0.35, 0.62, 0.30, 0.68, 0.90]), // Air Transat
            ("POE", [0.97, 0.97, 0.97, 0.08, 0.15, 0.30, 0.60, 0.65, 0.72]), // Porter
            ("SCX", [0.97, 0.97, 0.97, 0.05, 0.20, 0.45, 0.92, 0.45, 0.10]), // Sun Country
            ("VXP", [0.97, 0.97, 0.97, 0.30, 0.15, 0.50, 0.98, 0.75, 0.15]), // Avelo
            ("AMX", [0.95, 0.95, 0.96, 0.04, 0.14, 0.38, 0.78, 0.10, 0.18]), // Aeromexico
            ("KAP", [0.97, 0.97, 0.97, 0.05, 0.22, 0.45, 0.55, 0.70, 0.85]), // Cape Air
            ("DHK BCS DAE BOX DHL", [0.98, 0.80, 0.05, 0.98, 0.80, 0.05, 0.82, 0.05, 0.10]), // DHL
            ("CLX", [0.95, 0.95, 0.96, 0.80, 0.08, 0.14, 0.50, 0.54, 0.60]), // Cargolux
            ("GTI", [0.95, 0.95, 0.96, 0.05, 0.15, 0.38, 0.75, 0.60, 0.25]), // Atlas Air
            ("OAE", [0.96, 0.96, 0.97, 0.06, 0.18, 0.42, 0.55, 0.62, 0.72]), // Omni
            ("ATN", [0.96, 0.96, 0.97, 0.08, 0.22, 0.50, 0.75, 0.12, 0.16]), // Air Transport International
            ("NCR", [0.96, 0.96, 0.97, 0.75, 0.10, 0.16, 0.06, 0.16, 0.40]), // National
            ("CKS", [0.96, 0.96, 0.96, 0.78, 0.08, 0.12, 0.85, 0.65, 0.15]), // Kalitta
            ("KAL", [0.52, 0.74, 0.88, 0.40, 0.64, 0.82, 0.05, 0.20, 0.48]), // Korean Air
            ("CPA", [0.95, 0.96, 0.95, 0.00, 0.38, 0.36, 0.55, 0.65, 0.62]), // Cathay Pacific
            ("JAL", [0.97, 0.97, 0.97, 0.78, 0.04, 0.10, 0.70, 0.70, 0.72]), // Japan Airlines
            ("ANA", [0.97, 0.97, 0.98, 0.05, 0.15, 0.45, 0.30, 0.58, 0.88]), // All Nippon
            ("SIA", [0.97, 0.97, 0.97, 0.05, 0.12, 0.32, 0.82, 0.62, 0.20]), // Singapore Airlines
        ]
        var result: [String: AircraftLivery] = [:]
        for (codes, c) in table {
            let livery = AircraftLivery(
                body: AircraftPaint(c[0], c[1], c[2]),
                tail: AircraftPaint(c[3], c[4], c[5]),
                accent: AircraftPaint(c[6], c[7], c[8])
            )
            for code in codes.split(separator: " ") { result[String(code)] = livery }
        }
        return result
    }()

    /// Words in the operator's name, for when the callsign doesn't say.
    private static let moreNames: [(String, String)] = [
        ("VIRGIN ATLANTIC", "VIR"),
        ("AER LINGUS", "EIN"),
        ("ICELANDAIR", "ICE"),
        ("SCANDINAVIAN", "SAS"),
        ("SWISS INTERNATIONAL", "SWR"),
        ("AUSTRIAN", "AUA"),
        ("IBERIA", "IBE"),
        ("LOT POLISH", "LOT"),
        ("FINNAIR", "FIN"),
        ("BRUSSELS AIRLINES", "BEL"),
        ("CONDOR", "CFG"),
        ("TURKISH", "THY"),
        ("EMIRATES", "UAE"),
        ("QATAR AIRWAYS", "QTR"),
        ("ETIHAD", "ETD"),
        ("SAUDIA", "SVA"),
        ("AIR INDIA", "AIC"),
        ("EL AL", "ELY"),
        ("ROYAL AIR MAROC", "RAM"),
        ("ETHIOPIAN", "ETH"),
        ("NORSE", "NBT"),
        ("WESTJET", "WJA"),
        ("AIR TRANSAT", "TSC"),
        ("PORTER AIR", "POE"),
        ("SUN COUNTRY", "SCX"),
        ("AVELO", "VXP"),
        ("AEROMEXICO", "AMX"),
        ("CAPE AIR", "KAP"),
        ("DHL", "DHK"),
        ("CARGOLUX", "CLX"),
        ("ATLAS AIR", "GTI"),
        ("OMNI AIR", "OAE"),
        ("AIR TRANSPORT INTERNATIONAL", "ATN"),
        ("KALITTA", "CKS"),
        ("KOREAN AIR", "KAL"),
        ("CATHAY", "CPA"),
        ("JAPAN AIRLINES", "JAL"),
        ("ALL NIPPON", "ANA"),
        ("SINGAPORE AIRLINES", "SIA")
    ]
}

/// Everything that decides how a plane's picture looks, except its attitude.
struct AircraftModelDescriptor: Hashable {
    let shape: AircraftShape
    let livery: AircraftLivery
}
