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
    /// False only for the first moment after launch, before the saved sign-in
    /// has been read. Avoids flashing the login screen (and starting its
    /// video) for people who are already signed in.
    @State private var didReadSavedSignIn = false
    @State private var authListenerHandle: AuthStateDidChangeListenerHandle?
    // The Settings "Dark Mode" switch wasn't applied anywhere. On = always dark,
    // off = follow the system setting.
    @AppStorage("darkMode") private var darkMode = false
    // Welcome screens (home airport, units, alerts, privacy) on first launch.
    @AppStorage(SettingsKeys.onboardingCompleted) private var onboardingCompleted = false

    var body: some View {
        Group {
            if let screen = ScreenshotMode.screen {
                ScreenshotMode.view(for: screen)
            } else if !didReadSavedSignIn {
                Color(.systemBackground).ignoresSafeArea()
            } else if isLoggedIn {
                HomeView(isLoggedIn: $isLoggedIn)
            } else {
                LoginView(isLoggedIn: $isLoggedIn)
            }
        }
        .onAppear {
            if !didReadSavedSignIn {
                // Firebase keeps the last signed-in user on the phone, so open
                // straight into the app with it. Before, Home waited for a
                // network round trip (user.reload) and showed the login screen
                // meanwhile; the listener below still double-checks online.
                isLoggedIn = Auth.auth().currentUser?.isEmailVerified ?? false
                didReadSavedSignIn = true
            }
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
                        // Offline or a slow network shouldn't sign anyone out:
                        // keep the saved state unless the account itself is gone.
                        isLoggedIn = Self.signInWasRevoked(error) ? false : user.isEmailVerified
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
            get: { !onboardingCompleted && ScreenshotMode.screen == nil },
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

    /// Firebase Auth error codes meaning the saved sign-in is no longer valid:
    /// user disabled (17005), user not found (17011), invalid user token
    /// (17017), user token expired (17021).
    private static func signInWasRevoked(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == "FIRAuthErrorDomain"
            && [17005, 17011, 17017, 17021].contains(nsError.code)
    }
}

/// Opens the app straight on one screen, without signing in, so the build check
/// can take pictures of it: launch with `-screenshot myShift`. Debug builds
/// only; in TestFlight and App Store builds `screen` is always nil.
enum ScreenshotMode {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshot")
        #else
        return nil
        #endif
    }

    @ViewBuilder
    static func view(for screen: String) -> some View {
        switch screen {
        case "home": HomeView(isLoggedIn: .constant(true))
        case "login": LoginView(isLoggedIn: .constant(false))
        case "welcome": OnboardingView()
        case "board": NavigationStack { FlightListView() }
        case "myShift": NavigationStack { MyShiftView() }
        // The end of the list, which a picture of the top cuts off.
        case "myShiftEnd": NavigationStack { MyShiftView() }.defaultScrollAnchor(.bottom)
        case "turnarounds": NavigationStack { TurnaroundView() }
        case "map": NavigationStack { MapairplaneView() }
        case "search": NavigationStack { FlightSearchView() }
        case "status": NavigationStack { AirportStatusView() }
        case "bagTag": NavigationStack { BagTagView() }
        case "aircraft": NavigationStack { AircraftArtworkView() }
        #if DEBUG
        case "planesTilted": AircraftMarkerSampleView(tilt: 55)
        case "planesFlat": AircraftMarkerSampleView(tilt: 0)
        case "planesFar": AircraftMarkerSampleView(tilt: 0, distance: 500_000)
        case "planesGate": AircraftMarkerSampleView(tilt: 0, distance: 1_500, isOnImagery: true)
        #endif
        default: Text(verbatim: "Unknown screen: \(screen)")
        }
    }
}
