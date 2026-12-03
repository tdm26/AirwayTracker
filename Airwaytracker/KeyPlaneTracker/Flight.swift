//
//  Flight.swift
//  Airwaytrack
//
//  Created by CodeU on 11/25/25.
//


import SwiftUI// Core model used everywhere
import Foundation

struct Flight: Identifiable {
    let id = UUID()

    let airline: String          // "American"
    let flightNumber: String     // "5891"
    let city: String             // "Philadelphia, PA"
    let time: String             // "11:13P"
    var remarks: String          // "ON TIME" or "11:17P"
    let bagOrGate: String        // "1", "5", etc.
    let isArrival: Bool          // true = arrival, false = departure

    /// Date this flight belongs to (assigned by FlightFetcher.assignDates)
    var date: Date = Date()

    /// True when the table rolled this flight into the next calendar day.
    var rolledOverToNextDay: Bool = false

    /// ✈️ New: Aircraft type code, e.g. "E145", "CRJ700"
    var aircraftType: String

    // Convenience init so older call sites that don't know type yet still compile
    init(
        airline: String,
        flightNumber: String,
        city: String,
        time: String,
        remarks: String,
        bagOrGate: String,
        isArrival: Bool,
        date: Date = Date(),
        rolledOverToNextDay: Bool = false,
        aircraftType: String = ""
    ) {
        self.airline = airline
        self.flightNumber = flightNumber
        self.city = city
        self.time = time
        self.remarks = remarks
        self.bagOrGate = bagOrGate
        self.isArrival = isArrival
        self.date = date
        self.rolledOverToNextDay = rolledOverToNextDay
        self.aircraftType = aircraftType
    }
}
