//
//  TrackedFlightRecord.swift
//  Airwaytracker
//
//  A tracked flight as stored in Firestore at users/{uid}/trackedFlights/{id}.
//  Written by the device that is tracking it, read by the user's other devices
//  and by friends who follow the user's share code.
//

import Foundation
import FirebaseFirestore

struct TrackedFlightRecord: Identifiable, Equatable {
    /// Same value as FlightRowViewModel.trackID, e.g. "AA5891_2026-12-03".
    let id: String

    var ownerUid: String
    var ownerName: String

    var airlineCode: String          // "AA"
    var flightNumber: String         // "5891"
    var city: String                 // "Philadelphia, PA"
    var originCode: String           // "PHL"
    var destinationCode: String      // "BGR"
    var isArrival: Bool
    var scheduledTime: String        // "11:13P" as shown on the board
    var flightDate: Date

    var status: String
    var progress: Double
    var eta: Date?
    var gate: String?
    var aircraftType: String?
    var tailNumber: String?

    // Last live position, when an aircraft was matched.
    var latitude: Double?
    var longitude: Double?
    var altitudeFeet: Double?
    var speedKnots: Double?
    var liveSources: [String]

    var deviceName: String
    var updatedAt: Date

    var displayFlightNumber: String { "\(airlineCode) \(flightNumber)" }

    var hasLivePosition: Bool { latitude != nil && longitude != nil }

    /// Records whose flight is long over are hidden, in case a device stopped
    /// tracking without being able to delete the record (offline, app deleted).
    var isExpired: Bool {
        let reference = eta ?? flightDate
        return Date().timeIntervalSince(max(reference, updatedAt)) > 12 * 3600
    }

    // MARK: Firestore mapping

    var firestoreData: [String: Any] {
        var data: [String: Any] = [
            "ownerUid": ownerUid,
            "ownerName": ownerName,
            "airlineCode": airlineCode,
            "flightNumber": flightNumber,
            "city": city,
            "originCode": originCode,
            "destinationCode": destinationCode,
            "isArrival": isArrival,
            "scheduledTime": scheduledTime,
            "flightDate": Timestamp(date: flightDate),
            "status": status,
            "progress": progress,
            "liveSources": liveSources,
            "deviceName": deviceName,
            "updatedAt": FieldValue.serverTimestamp()
        ]
        // NSNull clears a field that no longer has a value (e.g. aircraft lost).
        data["eta"] = firestoreValue(eta.map { Timestamp(date: $0) })
        data["gate"] = firestoreValue(gate)
        data["aircraftType"] = firestoreValue(aircraftType)
        data["tailNumber"] = firestoreValue(tailNumber)
        data["latitude"] = firestoreValue(latitude)
        data["longitude"] = firestoreValue(longitude)
        data["altitudeFeet"] = firestoreValue(altitudeFeet)
        data["speedKnots"] = firestoreValue(speedKnots)
        return data
    }

    init(
        id: String,
        ownerUid: String,
        ownerName: String,
        airlineCode: String,
        flightNumber: String,
        city: String,
        originCode: String,
        destinationCode: String,
        isArrival: Bool,
        scheduledTime: String,
        flightDate: Date,
        status: String,
        progress: Double,
        eta: Date?,
        gate: String?,
        aircraftType: String?,
        tailNumber: String?,
        latitude: Double? = nil,
        longitude: Double? = nil,
        altitudeFeet: Double? = nil,
        speedKnots: Double? = nil,
        liveSources: [String] = [],
        deviceName: String,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.ownerUid = ownerUid
        self.ownerName = ownerName
        self.airlineCode = airlineCode
        self.flightNumber = flightNumber
        self.city = city
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.isArrival = isArrival
        self.scheduledTime = scheduledTime
        self.flightDate = flightDate
        self.status = status
        self.progress = progress
        self.eta = eta
        self.gate = gate
        self.aircraftType = aircraftType
        self.tailNumber = tailNumber
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeFeet = altitudeFeet
        self.speedKnots = speedKnots
        self.liveSources = liveSources
        self.deviceName = deviceName
        self.updatedAt = updatedAt
    }

    init?(id: String, data: [String: Any]) {
        guard
            let ownerUid = data["ownerUid"] as? String,
            let flightNumber = data["flightNumber"] as? String
        else { return nil }

        func date(_ key: String) -> Date? {
            (data[key] as? Timestamp)?.dateValue()
        }
        func double(_ key: String) -> Double? {
            (data[key] as? NSNumber)?.doubleValue
        }

        self.id = id
        self.ownerUid = ownerUid
        self.ownerName = data["ownerName"] as? String ?? "Someone"
        self.airlineCode = data["airlineCode"] as? String ?? ""
        self.flightNumber = flightNumber
        self.city = data["city"] as? String ?? ""
        self.originCode = data["originCode"] as? String ?? "—"
        self.destinationCode = data["destinationCode"] as? String ?? "BGR"
        self.isArrival = data["isArrival"] as? Bool ?? true
        self.scheduledTime = data["scheduledTime"] as? String ?? ""
        self.flightDate = date("flightDate") ?? Date()
        self.status = data["status"] as? String ?? ""
        self.progress = min(max(double("progress") ?? 0, 0), 1)
        self.eta = date("eta")
        self.gate = data["gate"] as? String
        self.aircraftType = data["aircraftType"] as? String
        self.tailNumber = data["tailNumber"] as? String
        self.latitude = double("latitude")
        self.longitude = double("longitude")
        self.altitudeFeet = double("altitudeFeet")
        self.speedKnots = double("speedKnots")
        self.liveSources = data["liveSources"] as? [String] ?? []
        self.deviceName = data["deviceName"] as? String ?? ""
        // A pending server timestamp reads as nil until the write lands.
        self.updatedAt = date("updatedAt") ?? Date()
    }
}

/// The value itself, or NSNull so Firestore stores an explicit null.
func firestoreValue(_ value: Any?) -> Any {
    value ?? NSNull()
}

/// Someone whose tracked flights this user can see.
struct FollowedUser: Identifiable, Equatable {
    let id: String          // their uid
    var name: String
    var code: String
}

/// Someone who can see this user's tracked flights.
struct Follower: Identifiable, Equatable {
    let id: String          // their uid
    var name: String
}
