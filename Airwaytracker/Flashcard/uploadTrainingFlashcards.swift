//
//  uploadTrainingFlashcards.swift
//  Airwaytrack
//
//  Created by CodeU on 6/17/25.
//

import Foundation
import Firebase
import FirebaseFirestore
import FirebaseAuth

/// Uploads the built-in training deck. Returns `false` if nobody is signed in.
///
/// Each card gets a document ID derived from its term, so running this again
/// updates the same cards instead of adding a duplicate copy of the whole deck.
@discardableResult
func uploadTrainingFlashcards() -> Bool {
    guard let user = Auth.auth().currentUser else {
        print("User not logged in.")
        return false
    }

    let db = Firestore.firestore()
    let flashcards = [
        
        //page13
        "ABC Fire Extinguisher": "A fire extinguisher which may be used on any type of fire when a more appropriate extinguisher is not readily available.",
        "A/C": "An abbreviation for aircraft.",
        "Aft": "The section of the aircraft located behind the wings.",
        "Automated Load Planning System (ALPS)": "A program designed by Aerodata to ensure an aircraft's weight and balance limitations are followed and provide electronic passenger and cargo load closeouts to the flight crew.",
        "Auxiliary Power Unit (APU)": "A small turbine engine inside jet aircraft used to generate power for the aircraft's electrical system and the starting of engines.",
        "Air Traffic Control (ATC)": "The system by which the movement of aircraft are monitored and directed by ground personnel communicating with pilots via radio.",
        "Bag Room": "The area at the airport where ramp personnel are responsible for sorting and grouping baggage prior to loading it on the aircraft.",
        "Bag Claim": "A carousel or designated area of an airport where customers collect their inbound checked baggage.",
        "Beltloader": "A motorized vehicle with a conveyor belt which assists loading and offloading baggage and cargo to/from an aircraft cargo bin. Some are walk-behind models while others are driven.",
        "Bulk Out": "A term used when the maximum weight for a cargo compartment has been reached however, there is still room for more items to be loaded.",
        "Chocks": "Rubber blocks inserted in front of and behind an aircraft's tire to prevent the aircraft from moving while parked. Smaller chocks are also used on pieces of ground equipment.",
        "Comat": "A term used for Company Material being shipped as cargo.",
        "Cowling": "A removable metal covering which houses an aircraft's engine.",
        "Dangerous Goods": "Articles or substances, which can pose a risk to health, safety, property, or the environment and which are classified according to section 3 of the IATA Dangerous Goods Regulations.",
        
        //page14
           "Deice": "To remove all contaminations (snow, ice, freezing rain) from an aircraft surface before take-off.",
           "Deplane": "To leave an aircraft.",
           "Diamond of Safety": "The area created around an aircraft by placing six cones/approved safety devices at key locations. The Diamond of Safety indicates the area where caution must be taken around an aircraft.",
           "Domestic": "Flights that originate and terminate within the United States and its territories.",
           "Downline City": "The destination or next scheduled stop of a departing flight.",
           "ETA": "Estimated Time of Arrival.",
           "ETD": "Estimated Time of Departure.",
           "Expedited Bags": "Bags that have missed their original routing. These bags will be marked with a red/white Expedite Tag.",
           "FA": "Flight Attendant.",
           "Federal Aviation Administration (FAA)": "An agency in the Department of Transportation that is responsible for the safety of civilian aviation.",
           "FO": "First Officer.",
           "Foreign Object Debris (FOD)": "Any object that does not belong in or near aircraft and, as a result, can injure employees and damage aircraft.",
           "FLIFO": "A tool used by all departments to determine the present and future performance of a flight.",
           "Flight Deck": "The pilot’s compartment containing all controls as well as navigational and communication equipment used to fly the aircraft.",
           "Fuselage": "The body of the aircraft excluding the wings and tail.",
           "Gate": "Refers to the area where aircraft are parked, either singular or multiple positioning.",
           "Gate Agent": "The agent assigned to assist passengers during the deplaning or boarding of flights at a certain gate.",
        //page15
        "Ground Equipment": "Pieces of equipment necessary during the ground handling phase of a flight such as a tug, beltloader, GPU, bag cart, etc.",
           "Ground Power Unit (GPU)": "Units which supply aircraft with electric power while at the gate.",
           "Ground Support Equipment (GSE)": "GSE is the department that oversees the repair of ground equipment. GSE can also be used to describe ground equipment.",
           "Guideperson": "The person responsible for directing/marshalling an aircraft into or out of the gate. See also Pushback Operator.",
           "HAZMAT": "Short for Hazardous Materials.",
           "Human Remains (HR)": "The marketing term given to the service American Airlines provides for Human Remains shipments.",
           "Jet Blast": "Hot turbulent exhaust generated behind an engine when it is running.",
           "Jet Bridge": "A covered walkway connecting the terminal with the aircraft. It is used by passengers during the boarding/deplaning process to prevent them from having to walk on the ramp and exposing them to the weather.",
           "Lead In Line": "The broad line (usually yellow or white) painted on the ramp surface at each gate which gives the exact route and stopping point for inbound aircraft arriving at the gate. The line ensures adequate spacing between aircraft wing tips and other obstructions.",
           "Main Gear": "The landing gear on an aircraft located under the main fuselage, as opposed to the nose gear.",
           "Mobility Aids/Devices": "Manually or electronically powered devices which help individuals with mobility impairments to walk or improve their overall mobility.",
           "Nose Gear": "The landing gear on an aircraft located under the nose of the aircraft. The nose gear is where a connection is made for pushback of the aircraft as well as responsible for the nose wheel steering operations.",
           "Power Out": "The process by which an aircraft departs from a gate or parking spot under its own power.",
           "Pre-Conditioned Air Unit (PCA)": "A piece of ground equipment which provides cooled or heated air to the aircraft while at the gate for customer comfort.",
        //page16
        "Pilot In Command (PIC)": "The captain of the aircraft.",
           "Personal Protective Equipment (PPE)": "Items of clothing and equipment worn or used to protect an employee from exposure to hazards which could result in injury or illness.",
           "Personal Movement Devices (PMDs)": "Electrically powered recreational devices (hoverboards, electric skateboards/scooters, one wheels, etc.). These devices do not meet the criteria of a mobility aid and are NOT accepted for transport, even if the battery is removable.",
           "Priority Parcel Service (PPS)": "A counter-to-counter small package delivery service (with certain size and weight restrictions) handled through the baggage system.",
           "Panels": "Small cutouts in the fuselage of the aircraft where ground equipment is connected or where door controls are located. Refers to both access panels and servicing panels.",
           "Pushback": "The procedure that moves an aircraft from one area to another for the specific purpose of immediate aircraft departure with the flight crew onboard. Pushback operations include turning, stopping, forward, and rearward movement.",
           "Pushback Operator": "The person responsible for operating the pushback unit during pushback. This person also acts as the guideperson. See also Guideperson.",
           "Pushback Unit": "A vehicle used to tow, reposition and pushback aircraft. This can involve either the use of tow bar or be towbarless.",
           "Ramp": "The area of an airport designated for the movement, parking, loading, unloading, and servicing of aircraft.",
           "RampLink": "American’s mobile baggage scanning application used to record all the baggage and cargo as it is loaded onto an American Airlines aircraft.",
           "Remain Over Night (RON)": "Refers to aircraft which remain overnight at a station.",
           "Safety Clearance Lines": "Solid or broken lines painted on the ramp surface which define the outside edge of the Safety Envelope. The Safety Clearance Lines are NOT part of the Safety Envelope.",
           "Safety Envelope": "The term used to describe the area where the aircraft will be pulling into, parking, and the “footprint” around the aircraft. The Safety Envelope lies WITHIN the Safety Clearance Lines.",
        //page17
        "Safety Stop": "A smooth and even application of the brakes bringing the vehicle to a complete halt before entering the Diamond of Safety. The Safety Stop ensures the brakes of the vehicle are working properly.",
           "Ship ID": "A numeric control number assigned to each aircraft by American Airlines which is painted on the nose gear doors. This number may be used to verify an aircraft when initializing a flight in the Ramplink scanner.",
           "Static Wicks": "Long, thin extensions installed on the trailing edges of aircraft for the purpose of dissipating static electricity that can accumulate during flight by discharging it into the air.",
           "Sterile Area": "The portion of the airport which provides passengers access to board aircraft. Access to this area is controlled by the TSA, usually through screening.",
           "Tail Number": "An FAA registration number assigned to each aircraft which is painted on the fuselage near the tail of the aircraft. Tail numbers always begin with the letter N (for example: N900PS). This number is used to verify most aircraft when initializing a flight in the Ramplink.",
           "Taxi": "The forward movement of an aircraft on the ground under its own power.",
           "Tow Bar": "A specially designed wheeled bar which attaches to a specific point on the aircraft’s nose gear and is then connected to a pushback unit for the pushback procedure.",
           "Upline Station": "Refers to the previous stop for a flight, the city where the flight came from before arriving at your station.",
           "Walk Around": "A visual check conducted post-arrival and pre-departure for obvious signs of damage, fluid leaks, and that access panels and latches are closed/secured. The walk around must include the entire aircraft, including the wingtips and tail.",
           "Weight and Balance": "The proper loading of cargo and passengers for a flight to ensure the aircraft will be able to fly properly.",
           "Wing Walker": "An agent used to help guide an aircraft during arrival into, or departure from, the gate area by ensuring there is sufficient clearance between the aircraft and any obstacles."
    ]

    for (term, definition) in flashcards {
        let data: [String: Any] = [
            "question": term,
            "answer": definition
        ]

        db.collection("users")
            .document(user.uid)
            .collection("flashcards")
            .document(trainingCardDocumentID(for: term))
            .setData(data) { error in
                if let error = error {
                    print("Error uploading \(term): \(error.localizedDescription)")
                } else {
                    print("Uploaded flashcard: \(term)")
                }
            }
    }
    return true
}

/// Firestore document IDs can't contain "/" (e.g. "A/C"), so build a safe, stable ID.
private func trainingCardDocumentID(for term: String) -> String {
    let slug = term
        .lowercased()
        .map { $0.isLetter || $0.isNumber ? $0 : "-" }
    return "training-" + String(slug)
}

