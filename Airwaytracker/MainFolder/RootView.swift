//
//  RootView.swift
//  Airwaytrack
//
//  Created by CodeU on 6/19/25.
//
import SwiftUI
import FirebaseAuth

struct RootView: View {
    @State private var isLoggedIn = false
    @State private var authListenerHandle: AuthStateDidChangeListenerHandle?
    // The Settings "Dark Mode" switch wasn't applied anywhere. On = always dark,
    // off = follow the system setting.
    @AppStorage("darkMode") private var darkMode = false
    // Welcome screens (home airport, units, alerts, privacy) on first launch.
    @AppStorage(SettingsKeys.onboardingCompleted) private var onboardingCompleted = false

    var body: some View {
        Group {
            if isLoggedIn {
                HomeView(isLoggedIn: $isLoggedIn)
            } else {
                LoginView(isLoggedIn: $isLoggedIn)
            }
        }
        .onAppear {
            // onAppear can fire more than once; don't stack auth listeners.
            guard authListenerHandle == nil else { return }
            authListenerHandle = Auth.auth().addStateDidChangeListener { _, user in
                guard let user = user else {
                    isLoggedIn = false
                    return
                }

                // Reload to ensure email verification status is current
                user.reload { error in
                    if let error = error {
                        print("❌ Failed to reload user: \(error.localizedDescription)")
                        isLoggedIn = false
                    } else {
                        isLoggedIn = user.isEmailVerified
                        print("✅ Auth listener triggered. Email verified: \(user.isEmailVerified)")
                    }
                }
            }
        }
        .preferredColorScheme(darkMode ? .dark : nil)
        // Text follows the iPhone's Text Size setting (Dynamic Type) everywhere. The
        // largest accessibility sizes are capped at AX3 so the dense flight cards and
        // map overlays stay usable instead of breaking apart.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .fullScreenCover(isPresented: Binding(
            get: { !onboardingCompleted },
            set: { showing in if !showing { onboardingCompleted = true } }
        )) {
            OnboardingView()
        }
        // Start/stop syncing tracked flights, favorites and the logbook with the signed-in account.
        .onChange(of: isLoggedIn) {
            if isLoggedIn {
                TrackedFlightsStore.shared.start()
                FavoritesStore.shared.start()
                LogbookStore.shared.start()
            } else {
                TrackedFlightsStore.shared.stop()
                FavoritesStore.shared.stop()
                LogbookStore.shared.stop()
            }
        }
        .onDisappear {
            if let handle = authListenerHandle {
                Auth.auth().removeStateDidChangeListener(handle)
                authListenerHandle = nil
            }
        }
    }
}
