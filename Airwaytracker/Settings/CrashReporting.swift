//
//  CrashReporting.swift
//  Airwaytracker
//
//  Firebase Crashlytics: sends a report when the app crashes so problems can
//  be fixed. Reports hold technical details (what code was running, phone
//  model, iOS version), not the user's name, email or location.
//  Users can turn it off in Settings > Privacy.
//

import Foundation
import FirebaseCrashlytics

enum CrashReporting {

    /// On unless the user turned it off.
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: SettingsKeys.crashReportsEnabled) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: SettingsKeys.crashReportsEnabled)
            apply()
        }
    }

    /// Call right after FirebaseApp.configure().
    static func configure() {
        apply()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        Crashlytics.crashlytics().setCustomValue("\(version) (\(build))", forKey: "app_version")
    }

    static func apply() {
        #if DEBUG
        // Don't fill the dashboard with crashes from Xcode test runs.
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(false)
        #else
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(isEnabled)
        #endif
    }

    /// Logs an error that didn't crash the app but is worth knowing about.
    static func record(_ error: Error, context: String) {
        print("[CrashReporting] \(context):", error.localizedDescription)
        Crashlytics.crashlytics().log(context)
        Crashlytics.crashlytics().record(error: error)
    }

    /// A short breadcrumb that shows up in the next crash report.
    static func log(_ message: String) {
        Crashlytics.crashlytics().log(message)
    }
}
