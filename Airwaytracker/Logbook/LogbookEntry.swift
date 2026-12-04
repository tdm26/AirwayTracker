//
//  LogbookEntry.swift
//  Airwaytracker
//
//  One flight in your personal logbook: a flight you worked on the ramp or a
//  flight you flew on. Stored in Firestore at users/{uid}/logbook/{id}.
//

import Foundation
import CoreLocation
import FirebaseFirestore

struct LogbookEntry: Identifiable, Equatable {
    enum Role: String, CaseIterable, Identifiable {
        case worked
        case flown

        var id: String { rawValue }

        var title: String {
            switch self {
            case .worked: return "Worked"
            case .flown: return "Flew on"
            }
        }

        var systemImage: String {
            switch self {
            case .worked: return "wrench.and.screwdriver.fill"
            case .flown: return "airplane"
            }
        }
    }

    var id: String
    var date: Date
    var role: Role
    var airlineCode: String
    var flightNumber: String
    var originCode: String
    var destinationCode: String
    var aircraftType: String
    var tailNumber: String
    var gate: String
    var notes: String
    /// Block time in minutes, when known.
    var durationMinutes: Int?
    var createdAt: Date

    var displayFlightNumber: String {
        let flight = "\(airlineCode) \(flightNumber)".trimmingCharacters(in: .whitespaces)
        return flight.isEmpty ? "Flight" : flight
    }

    var routeText: String {
        "\(originCode.isEmpty ? "—" : originCode) → \(destinationCode.isEmpty ? "—" : destinationCode)"
    }

    /// Great-circle distance in statute miles, when both airports are known.
    var distanceMiles: Double? {
        guard
            let a = LogbookAirports.coordinate(for: originCode),
            let b = LogbookAirports.coordinate(for: destinationCode)
        else { return nil }
        let meters = CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        return meters / 1609.344
    }

    static func blank(role: Role = .worked) -> LogbookEntry {
        LogbookEntry(
            id: UUID().uuidString,
            date: Date(),
            role: role,
            airlineCode: "AA",
            flightNumber: "",
            originCode: "",
            destinationCode: "BGR",
            aircraftType: "",
            tailNumber: "",
            gate: "",
            notes: "",
            durationMinutes: nil,
            createdAt: Date()
        )
    }

    // MARK: Firestore

    var firestoreData: [String: Any] {
        [
            "date": Timestamp(date: date),
            "role": role.rawValue,
            "airlineCode": airlineCode,
            "flightNumber": flightNumber,
            "originCode": originCode,
            "destinationCode": destinationCode,
            "aircraftType": aircraftType,
            "tailNumber": tailNumber,
            "gate": gate,
            "notes": notes,
            "durationMinutes": firestoreValue(durationMinutes),
            "createdAt": Timestamp(date: createdAt)
        ]
    }

    init(
        id: String,
        date: Date,
        role: Role,
        airlineCode: String,
        flightNumber: String,
        originCode: String,
        destinationCode: String,
        aircraftType: String,
        tailNumber: String,
        gate: String,
        notes: String,
        durationMinutes: Int?,
        createdAt: Date
    ) {
        self.id = id
        self.date = date
        self.role = role
        self.airlineCode = airlineCode
        self.flightNumber = flightNumber
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.aircraftType = aircraftType
        self.tailNumber = tailNumber
        self.gate = gate
        self.notes = notes
        self.durationMinutes = durationMinutes
        self.createdAt = createdAt
    }

    init?(id: String, data: [String: Any]) {
        guard let date = (data["date"] as? Timestamp)?.dateValue() else { return nil }
        self.id = id
        self.date = date
        self.role = Role(rawValue: data["role"] as? String ?? "") ?? .worked
        self.airlineCode = data["airlineCode"] as? String ?? ""
        self.flightNumber = data["flightNumber"] as? String ?? ""
        self.originCode = data["originCode"] as? String ?? ""
        self.destinationCode = data["destinationCode"] as? String ?? ""
        self.aircraftType = data["aircraftType"] as? String ?? ""
        self.tailNumber = data["tailNumber"] as? String ?? ""
        self.gate = data["gate"] as? String ?? ""
        self.notes = data["notes"] as? String ?? ""
        self.durationMinutes = (data["durationMinutes"] as? NSNumber)?.intValue
        self.createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? date
    }
}

// MARK: - Airports

/// Airport lookups for the logbook: Bangor plus every airport on the BGR route map.
enum LogbookAirports {
    static let bangor = CLLocationCoordinate2D(latitude: 44.8074, longitude: -68.8281)

    static func coordinate(for code: String) -> CLLocationCoordinate2D? {
        let upper = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper == "BGR" { return bangor }
        return BGRRouteNetwork.airport(code: upper)?.coordinate
    }

    /// "Philadelphia, PA" -> "PHL" when the board city is on the route map.
    static func code(forBoardCity city: String, airline: String = "American") -> String? {
        BGRRouteNetwork.airport(matchingBoardCity: city, airline: airline)?.code
    }
}

// MARK: - Stats

struct LogbookStats {
    struct Count: Identifiable {
        let label: String
        let count: Int
        var id: String { label }
    }

    struct Month: Identifiable {
        let start: Date
        let count: Int
        var id: Date { start }
    }

    let total: Int
    let worked: Int
    let flown: Int
    let thisMonth: Int
    let thisYear: Int
    let totalMiles: Double
    let totalMinutes: Int
    let distinctAirports: Int
    let distinctTails: Int
    let topAircraft: [Count]
    let topAirports: [Count]
    let lastTwelveMonths: [Month]

    init(entries: [LogbookEntry], now: Date = Date(), calendar: Calendar = .current) {
        total = entries.count
        worked = entries.filter { $0.role == .worked }.count
        flown = entries.filter { $0.role == .flown }.count
        thisMonth = entries.filter { calendar.isDate($0.date, equalTo: now, toGranularity: .month) }.count
        thisYear = entries.filter { calendar.isDate($0.date, equalTo: now, toGranularity: .year) }.count
        totalMiles = entries.compactMap(\.distanceMiles).reduce(0, +)
        totalMinutes = entries.compactMap(\.durationMinutes).reduce(0, +)

        let airports = entries.flatMap { [$0.originCode, $0.destinationCode] }
            .map { $0.uppercased() }
            .filter { !$0.isEmpty }
        distinctAirports = Set(airports).count
        distinctTails = Set(entries.map { $0.tailNumber.uppercased() }.filter { !$0.isEmpty }).count

        topAircraft = Self.top(entries.map { $0.aircraftType.uppercased() }, limit: 4)
        // Bangor is on nearly every line, so leave it out of "top airports".
        topAirports = Self.top(airports.filter { $0 != "BGR" }, limit: 4)

        var months: [Month] = []
        let thisMonthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        for offset in stride(from: 11, through: 0, by: -1) {
            guard
                let start = calendar.date(byAdding: .month, value: -offset, to: thisMonthStart)
            else { continue }
            let count = entries.filter { calendar.isDate($0.date, equalTo: start, toGranularity: .month) }.count
            months.append(Month(start: start, count: count))
        }
        lastTwelveMonths = months
    }

    private static func top(_ values: [String], limit: Int) -> [Count] {
        var counts: [String: Int] = [:]
        for value in values where !value.isEmpty {
            counts[value, default: 0] += 1
        }
        return counts
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit)
            .map { Count(label: $0.key, count: $0.value) }
    }
}
