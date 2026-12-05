//
//  AirlineBranding.swift
//  Airwaytracker
//
//  A color for each airline, so planes on the map and flight cards are easy to
//  tell apart at a glance. Colors are close to each airline's own, but they're
//  plain colors: no logos or artwork.
//

import SwiftUI

struct AirlineBrand: Equatable {
    /// Short code shown in badges ("AA", "DL").
    let code: String
    let name: String
    let color: Color
    /// Text/icon color that reads well on `color`.
    let foreground: Color

    static let unknown = AirlineBrand(code: "", name: "", color: AppTheme.accent, foreground: .white)

    /// Looks up an airline from whatever we have: an ICAO callsign ("AAL1234",
    /// "ENY3456"), an IATA code ("AA") or a name ("American Airlines", "Piedmont").
    static func lookup(_ raw: String?) -> AirlineBrand {
        guard let raw else { return .unknown }
        let text = raw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .unknown }

        // 1. ICAO callsign prefix: three letters, then the flight number.
        let letters = String(text.prefix { $0.isLetter })
        if letters.count == 3, let brand = byICAO[letters] {
            return brand
        }

        // 2. Exact IATA code.
        if let brand = byIATA[letters] ?? byIATA[text] {
            return brand
        }

        // 3. Airline name.
        for (needle, brand) in byName where text.contains(needle) {
            return brand
        }
        return .unknown
    }

    // MARK: Table

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r, green: g, blue: b)
    }

    static let american = AirlineBrand(code: "AA", name: "American", color: rgb(0.04, 0.44, 0.78), foreground: .white)
    /// American Eagle regionals (Piedmont, Envoy, PSA): same family, lighter blue.
    static let americanEagle = AirlineBrand(code: "AA", name: "American Eagle", color: rgb(0.10, 0.58, 0.86), foreground: .white)
    static let delta = AirlineBrand(code: "DL", name: "Delta", color: rgb(0.78, 0.07, 0.19), foreground: .white)
    static let united = AirlineBrand(code: "UA", name: "United", color: rgb(0.05, 0.25, 0.62), foreground: .white)
    static let jetBlue = AirlineBrand(code: "B6", name: "JetBlue", color: rgb(0.02, 0.29, 0.66), foreground: .white)
    static let southwest = AirlineBrand(code: "WN", name: "Southwest", color: rgb(0.20, 0.34, 0.76), foreground: .white)
    static let allegiant = AirlineBrand(code: "G4", name: "Allegiant", color: rgb(0.89, 0.44, 0.06), foreground: .white)
    static let breeze = AirlineBrand(code: "MX", name: "Breeze", color: rgb(0.05, 0.52, 0.62), foreground: .white)
    static let spirit = AirlineBrand(code: "NK", name: "Spirit", color: rgb(0.98, 0.83, 0.10), foreground: .black)
    static let frontier = AirlineBrand(code: "F9", name: "Frontier", color: rgb(0.05, 0.47, 0.27), foreground: .white)
    static let alaska = AirlineBrand(code: "AS", name: "Alaska", color: rgb(0.02, 0.34, 0.50), foreground: .white)
    static let airCanada = AirlineBrand(code: "AC", name: "Air Canada", color: rgb(0.85, 0.11, 0.16), foreground: .white)
    static let westJet = AirlineBrand(code: "WS", name: "WestJet", color: rgb(0.00, 0.55, 0.56), foreground: .white)
    static let fedEx = AirlineBrand(code: "FX", name: "FedEx", color: rgb(0.33, 0.10, 0.58), foreground: .white)
    static let ups = AirlineBrand(code: "5X", name: "UPS", color: rgb(0.40, 0.26, 0.12), foreground: .white)
    /// Regional airlines that fly for several majors.
    static let regional = AirlineBrand(code: "", name: "Regional", color: rgb(0.38, 0.46, 0.58), foreground: .white)

    private static let byICAO: [String: AirlineBrand] = [
        "AAL": american,
        "ENY": americanEagle, "PDT": americanEagle, "JIA": americanEagle,
        "DAL": delta, "EDV": delta,
        "UAL": united,
        "JBU": jetBlue,
        "SWA": southwest,
        "AAY": allegiant,
        "MXY": breeze,
        "NKS": spirit,
        "FFT": frontier,
        "ASA": alaska, "QXE": alaska,
        "ACA": airCanada, "JZA": airCanada, "ROU": airCanada,
        "WJA": westJet, "WEN": westJet,
        "FDX": fedEx,
        "UPS": ups,
        "RPA": regional, "SKW": regional, "ASH": regional, "GJS": regional, "CPZ": regional
    ]

    private static let byIATA: [String: AirlineBrand] = [
        "AA": american, "PT": americanEagle, "MQ": americanEagle, "OH": americanEagle,
        "DL": delta, "9E": delta,
        "UA": united,
        "B6": jetBlue,
        "WN": southwest,
        "G4": allegiant,
        "MX": breeze,
        "NK": spirit,
        "F9": frontier,
        "AS": alaska,
        "AC": airCanada,
        "WS": westJet,
        "FX": fedEx,
        "5X": ups
    ]

    // Checked in order, so longer names come before ones they contain.
    private static let byName: [(String, AirlineBrand)] = [
        ("AMERICAN EAGLE", americanEagle),
        ("PIEDMONT", americanEagle),
        ("ENVOY", americanEagle),
        ("PSA", americanEagle),
        ("AMERICAN", american),
        ("ENDEAVOR", delta),
        ("DELTA", delta),
        ("UNITED", united),
        ("JETBLUE", jetBlue),
        ("SOUTHWEST", southwest),
        ("ALLEGIANT", allegiant),
        ("BREEZE", breeze),
        ("SPIRIT", spirit),
        ("FRONTIER", frontier),
        ("ALASKA", alaska),
        ("AIR CANADA", airCanada),
        ("WESTJET", westJet),
        ("FEDEX", fedEx),
        ("UPS", ups),
        ("REPUBLIC", regional),
        ("SKYWEST", regional),
        ("MESA", regional)
    ]
}

/// Airline code in a capsule of the airline's color ("AA" in American blue).
struct AirlineBadge: View {
    let brand: AirlineBrand
    /// Text to show; defaults to the airline's code.
    var text: String? = nil

    init(_ airline: String?, text: String? = nil) {
        self.brand = AirlineBrand.lookup(airline)
        self.text = text
    }

    var body: some View {
        let label = text ?? (brand.code.isEmpty ? "—" : brand.code)
        Text(label)
            .font(.caption2.weight(.heavy))
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(brand.foreground)
            .background(brand.color.gradient, in: Capsule())
            .accessibilityLabel(brand.name.isEmpty ? label : brand.name)
    }
}
