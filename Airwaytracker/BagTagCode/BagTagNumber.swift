//
//  BagTagNumber.swift
//  Airwaytracker
//
//  Reads the number under a bag tag's barcode. Every airline prints the same
//  ten digits (IATA's "license plate"):
//
//      7 001 855606
//      | |   └ the bag's own number
//      | └ the airline that issued the tag (001 = American)
//      └ the kind of tag (2 = rush bag)
//
//  Tags also show a short form for people: the airline's two letters and the
//  last six digits, "AA 855606".
//
//  Sources: IATA white paper on baggage LPN issuance (leading digit and
//  layout), IATA RAM/ISPA member list (airline numbers).
//

import Foundation

struct BagTagNumber: Equatable {
    enum Kind: Equatable {
        case normal
        /// Leading 0: used for bags that change airlines.
        case interline
        /// Leading 1: printed ahead of time for when the bag system is down.
        case fallback
        /// Leading 2: a bag that missed its flight and is being sent on.
        case rush

        var title: String {
            switch self {
            case .normal: return "Regular tag"
            case .interline: return "Interline tag"
            case .fallback: return "Fallback tag"
            case .rush: return "Rush tag"
            }
        }

        var explanation: String {
            switch self {
            case .normal: return "A normal checked bag."
            case .interline: return "Used for bags that travel on more than one airline."
            case .fallback: return "Printed ahead of time for when the bag system is down. Check the flight and destination on the tag."
            case .rush: return "This bag missed its flight and is being sent on without its owner."
            }
        }
    }

    struct Issuer: Equatable {
        let number: String   // "001"
        let code: String     // "AA"
        let name: String     // "American"
    }

    /// nil when only the short form was typed, because it doesn't say.
    let kind: Kind?
    /// The three digits, when the full number was typed.
    let issuerNumber: String?
    /// nil when the airline isn't in the app's list.
    let issuer: Issuer?
    /// The last six digits.
    let serial: String

    /// "AA 855606", as printed in large type on most tags.
    var shortForm: String? {
        issuer.map { "\($0.code) \(serial)" }
    }

    /// Accepts the ten digits, the short form, or the two letters followed by
    /// all ten digits, with or without spaces and dashes. nil for anything else.
    init?(_ text: String) {
        let compact = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard compact.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }

        let digits: Substring
        var letters: String?
        if compact.count == 8 || compact.count == 12 {
            // Airline codes can hold a digit (G4, B6), but not two.
            let code = compact.prefix(2)
            guard code.contains(where: \.isLetter) else { return nil }
            letters = String(code)
            digits = compact.dropFirst(2)
        } else {
            digits = compact[...]
        }
        guard digits.allSatisfy(\.isNumber) else { return nil }

        switch digits.count {
        case 10:
            let number = String(digits.dropFirst().prefix(3))
            switch digits.first {
            case "0": kind = .interline
            case "1": kind = .fallback
            case "2": kind = .rush
            default: kind = .normal
            }
            issuerNumber = number
            issuer = Self.issuers.first { $0.number == number }
        case 6:
            guard let letters else { return nil }
            kind = nil
            issuerNumber = nil
            issuer = Self.issuers.first { $0.code == letters }
        default:
            return nil
        }
        serial = String(digits.suffix(6))
    }

    /// The airlines at Bangor first, then others whose bags connect through.
    static let issuers: [Issuer] = [
        Issuer(number: "001", code: "AA", name: "American"),
        Issuer(number: "006", code: "DL", name: "Delta"),
        Issuer(number: "016", code: "UA", name: "United"),
        Issuer(number: "268", code: "G4", name: "Allegiant"),
        Issuer(number: "177", code: "MX", name: "Breeze"),
        Issuer(number: "279", code: "B6", name: "JetBlue"),
        Issuer(number: "027", code: "AS", name: "Alaska"),
        Issuer(number: "526", code: "WN", name: "Southwest"),
        Issuer(number: "422", code: "F9", name: "Frontier"),
        Issuer(number: "173", code: "HA", name: "Hawaiian"),
        Issuer(number: "337", code: "SY", name: "Sun Country"),
        Issuer(number: "014", code: "AC", name: "Air Canada"),
        Issuer(number: "838", code: "WS", name: "WestJet"),
        Issuer(number: "125", code: "BA", name: "British Airways"),
        Issuer(number: "932", code: "VS", name: "Virgin Atlantic"),
        Issuer(number: "053", code: "EI", name: "Aer Lingus"),
        Issuer(number: "108", code: "FI", name: "Icelandair"),
        Issuer(number: "220", code: "LH", name: "Lufthansa"),
        Issuer(number: "057", code: "AF", name: "Air France"),
        Issuer(number: "074", code: "KL", name: "KLM"),
        Issuer(number: "075", code: "IB", name: "Iberia"),
        Issuer(number: "235", code: "TK", name: "Turkish"),
        Issuer(number: "176", code: "EK", name: "Emirates"),
        Issuer(number: "157", code: "QR", name: "Qatar Airways"),
        Issuer(number: "131", code: "JL", name: "Japan Airlines"),
        Issuer(number: "081", code: "QF", name: "Qantas")
    ]
}
