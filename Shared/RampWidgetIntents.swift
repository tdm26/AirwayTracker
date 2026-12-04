//
//  RampWidgetIntents.swift
//  Airwaytracker (iPhone app) + FlightLiveActivityExtension (widgets)
//
//  The "Off block" button on the Ramp widget (Home Screen, Lock Screen and
//  StandBy). Tapping it ends that gate's turnaround without opening the app.
//
//  Target membership: Airwaytracker AND FlightLiveActivityExtensionExtension
//  (a widget button's intent has to be in both).
//

import AppIntents
import Foundation

struct OffBlockWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Off block"
    static var description = IntentDescription("Ends a running turnaround from the widget.")
    /// Only for the widget button; Siri uses "Off block" in RampIntents.swift.
    static var isDiscoverable: Bool = false

    @Parameter(title: "Turnaround")
    var recordID: String

    init() {}

    init(recordID: UUID) {
        self.recordID = recordID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: recordID) {
            TurnaroundShared.finish(id: id)
        }
        return .result()
    }
}
