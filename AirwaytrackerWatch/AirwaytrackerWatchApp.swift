//
//  AirwaytrackerWatchApp.swift
//  AirwaytrackerWatch
//
//  Apple Watch app: a quick look at the flights you're tracking, your
//  friends' flights and your favorites. The iPhone app sends the list over;
//  the Watch keeps the last copy so it still shows something offline.
//

import SwiftUI

@main
struct AirwaytrackerWatchApp: App {
    @StateObject private var model = WatchFlightsModel()

    var body: some Scene {
        WindowGroup {
            WatchFlightsView()
                .environmentObject(model)
        }
    }
}
