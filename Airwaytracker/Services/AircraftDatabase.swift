//
//  AircraftDatabase.swift
//  Airwaytracker
//
//  An aircraft database that ships inside the app: about 147,000 jets,
//  turboprops and military aircraft with their tail number, type, build year
//  and operator, plus every airline's name by radio code. It answers instantly
//  and works offline, so a flight card no longer needs the network to turn a
//  tail number into a type or a radar ID.
//
//  Built by tools/build_aircraft_database.py, which also describes the file
//  layout. Data: Mictronics / tar1090-db (ODC-By) and Virtual Radar Server
//  standing data (CC0), credited in Settings > Data Sources.
//

import Foundation

struct AircraftRecord: Equatable {
    /// Lowercase ICAO 24-bit address, e.g. "a50cb7".
    let hex: String
    let registration: String
    let typeCode: String
    let typeName: String
    let yearBuilt: Int?
    let operatorName: String?
}

final class AircraftDatabase: @unchecked Sendable {
    /// nil fields everywhere when the file is missing, so the app still runs.
    static let shared = AircraftDatabase(
        url: Bundle.main.url(forResource: "AircraftDatabase", withExtension: "bin")
    )

    private struct Header: Decodable {
        let count: Int
        let types: [[String]]
        let owners: [String]
        let airlines: [String: String]
    }

    private static let magic = Array("AWDB1\n".utf8)
    private static let registrationWidth = 8

    // Everything is read-only after init, so any thread may use it.
    private let bytes: [UInt8]
    private let header: Header?
    private let hexStart: Int
    private let typeStart: Int
    private let ownerStart: Int
    private let yearStart: Int
    private let registrationStart: Int

    var count: Int { header?.count ?? 0 }

    init(url: URL?) {
        let loaded = url.flatMap { try? Data(contentsOf: $0) }.map { [UInt8]($0) } ?? []
        var parsed: Header?
        var start = 0

        if loaded.count > 10, Array(loaded[0..<6]) == Self.magic {
            let length = (0..<4).reduce(0) { $0 | Int(loaded[6 + $1]) << (8 * $1) }
            start = 10 + length
            if start <= loaded.count {
                parsed = try? JSONDecoder().decode(Header.self, from: Data(loaded[10..<start]))
            }
        }

        let rows = parsed?.count ?? 0
        hexStart = start
        typeStart = hexStart + rows * 3
        ownerStart = typeStart + rows * 2
        yearStart = ownerStart + rows * 2
        registrationStart = yearStart + rows
        // A cut-off file would read out of bounds; treat it as missing.
        let isComplete = registrationStart + rows * Self.registrationWidth == loaded.count
        header = isComplete ? parsed : nil
        bytes = isComplete ? loaded : []
        if header == nil {
            print("[AircraftDatabase] not available")
        }
    }

    // MARK: - Lookups

    func record(hex: String?) -> AircraftRecord? {
        guard let hex, hex.count == 6, let target = Int(hex, radix: 16) else { return nil }
        var low = 0
        var high = count - 1
        while low <= high {
            let middle = (low + high) / 2
            let value = hexValue(at: middle)
            if value == target { return record(at: middle) }
            if value < target { low = middle + 1 } else { high = middle - 1 }
        }
        return nil
    }

    func record(registration: String?) -> AircraftRecord? {
        guard let wanted = Self.compactRegistration(registration) else { return nil }
        // US tails map straight to their hex code, which is a fast lookup.
        if let hex = USRegistration.hex(for: wanted) {
            return record(hex: hex)
        }
        let target = Array(wanted.utf8)
        return (0..<count).first { matches(target, row: $0) }.map(record(at:))
    }

    /// The radar ID for a tail number. Any US tail works, even one that isn't
    /// in the database.
    func hex(registration: String?) -> String? {
        guard let wanted = Self.compactRegistration(registration) else { return nil }
        return USRegistration.hex(for: wanted) ?? record(registration: wanted)?.hex
    }

    /// The airline flying a radio callsign: "RPA4420" is Republic Airways.
    /// nil for private planes, whose callsign is their tail number.
    func airlineName(callsign: String?) -> String? {
        guard let callsign = callsign?.trimmingCharacters(in: .whitespaces).uppercased(),
              callsign.count >= 4,
              callsign.prefix(3).allSatisfy({ $0.isASCII && $0.isLetter }),
              callsign.dropFirst(3).first?.isNumber == true else { return nil }
        return header?.airlines[String(callsign.prefix(3))]
    }

    // MARK: - Reading rows

    private func hexValue(at row: Int) -> Int {
        let at = hexStart + row * 3
        return Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16
    }

    private func short(at offset: Int) -> Int {
        Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
    }

    private func record(at row: Int) -> AircraftRecord {
        let type = header?.types[short(at: typeStart + row * 2)] ?? ["", ""]
        let owner = header?.owners[short(at: ownerStart + row * 2)] ?? ""
        let year = Int(bytes[yearStart + row])
        let regAt = registrationStart + row * Self.registrationWidth
        let registration = bytes[regAt..<(regAt + Self.registrationWidth)].prefix { $0 != 0 }
        let hex = String(hexValue(at: row), radix: 16)
        return AircraftRecord(
            hex: String(repeating: "0", count: 6 - hex.count) + hex,
            registration: String(decoding: registration, as: UTF8.self),
            typeCode: type[0],
            typeName: type[1],
            yearBuilt: year == 0 ? nil : 1900 + year,
            operatorName: owner.isEmpty ? nil : owner
        )
    }

    /// Compares without dashes: feeds send both "C-GJZA" and "CGJZA".
    private func matches(_ target: [UInt8], row: Int) -> Bool {
        let start = registrationStart + row * Self.registrationWidth
        var matched = 0
        for offset in start..<(start + Self.registrationWidth) {
            let byte = bytes[offset]
            if byte == 0 { break }
            if byte == UInt8(ascii: "-") { continue }
            guard matched < target.count, target[matched] == byte else { return false }
            matched += 1
        }
        return matched == target.count
    }

    private static func compactRegistration(_ raw: String?) -> String? {
        let text = (raw ?? "").uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return text.count >= 2 ? text : nil
    }
}

/// US tail numbers and radar IDs are two spellings of the same number: the
/// FAA hands out N1 to N99999 in order starting at hex A00001.
enum USRegistration {
    private static let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ") // no I or O
    private static let firstHex = 0xA00001
    /// How many registrations start with a given 1, 2, 3 or 4 digits.
    private static let blockSizes = [101_711, 10_111, 951, 35]
    /// Registrations that end right after a digit: none, one or two letters.
    private static let suffixCount = 601

    static func hex(for registration: String) -> String? {
        let text = Array(registration.uppercased())
        guard (2...6).contains(text.count), text[0] == "N",
              let first = digit(text[1]), first >= 1 else { return nil }

        var offset = (first - 1) * blockSizes[0]
        for position in 2..<max(2, text.count) {
            let character = text[position]
            if let value = digit(character) {
                // The fifth digit is last, so it has no suffixes of its own.
                offset += position == 5 ? 25 + value : suffixCount + value * blockSizes[position - 1]
                continue
            }
            // Letters can only be the last one or two characters.
            guard let letter = letters.firstIndex(of: character) else { return nil }
            if position == 5 {
                offset += 1 + letter
            } else {
                offset += 1 + letter * 25
                if position + 1 < text.count {
                    guard position + 2 == text.count,
                          let second = letters.firstIndex(of: text[position + 1]) else { return nil }
                    offset += 1 + second
                }
            }
            return String(firstHex + offset, radix: 16)
        }
        return String(firstHex + offset, radix: 16)
    }

    private static func digit(_ character: Character) -> Int? {
        character.isASCII ? character.wholeNumberValue : nil
    }
}
