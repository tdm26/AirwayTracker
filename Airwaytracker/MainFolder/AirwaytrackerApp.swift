import SwiftUI
import FirebaseCore
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {

        FirebaseApp.configure()
        // Crash reports (Firebase Crashlytics). Users can turn this off in Settings.
        CrashReporting.configure()

        // Offline support: bigger download cache, and know when we're offline.
        OfflineCache.configureSharedURLCache()
        NetworkMonitor.shared.start()

        // New users are asked about notifications on the welcome screens, after
        // being told what the alerts are for. Everyone else: this is a no-op
        // once they've answered, and asks anyone who never did.
        if UserDefaults.standard.bool(forKey: SettingsKeys.onboardingCompleted) {
            UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            ) { granted, error in
                print("Notification permission:", granted, "error:", String(describing: error))
            }
        }

        // Takeoff / landing / delay alerts, in the app and as push from the server.
        PushAlertsSetup.shared.configure(application)

        // Paid tier: does nothing while PaidTier.isEnabled is false.
        Task { @MainActor in Entitlements.shared.start() }

        // Send tracked flights and favorites to the Apple Watch app.
        MainActor.assumeIsolated {
            WatchSyncManager.shared.start()
            // Lets the live radar and other timers pause while the app is closed.
            AppActivity.shared.start()
        }

        return true
    }
}

@main
struct AirwaytrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear

        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // Each new board moves the ramp alerts, whichever screen is open.
                .onReceive(FlightFetcher.shared.$arrivals) { arrivals in
                    guard !arrivals.isEmpty else { return }
                    // @Published sends just before the value changes; wait for it.
                    Task { @MainActor in
                        RampArrivalAlerts.reschedule(from: FlightFetcher.shared)
                    }
                }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { BackgroundRefresh.schedule() }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.taskID)) {
            await BackgroundRefresh.run()
        }
    }
}
