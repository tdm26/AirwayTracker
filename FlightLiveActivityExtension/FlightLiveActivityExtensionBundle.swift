//
//  FlightLiveActivityExtensionBundle.swift
//  FlightLiveActivityExtension
//
//  Created by CodeU on 1/22/26.
//

import WidgetKit
import SwiftUI

@main
struct FlightLiveActivityExtensionBundle: WidgetBundle {
    var body: some Widget {
        FlightLiveActivityExtension()
        NextArrivalWidget()
        RampTurnaroundWidget()
        FlightLiveActivityExtensionLiveActivity()
    }
}
