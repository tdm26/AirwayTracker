//
//  ContentView.swift
//  Airwaytracker
//
//  Created by CodeU on 1/22/26.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Debug") {
                    NavigationLink("Live Activity Debug") {
                        LiveActivityDiagnosticsView()
                    }
                }

                Section("UI Previews") {
                    NavigationLink("Takeoff Airplane Animation") {
                        TakeoffAirplaneView()
                    }
                }
            }
            .navigationTitle("Developer Tools")
        }
    }
}

#Preview {
    ContentView()
}
