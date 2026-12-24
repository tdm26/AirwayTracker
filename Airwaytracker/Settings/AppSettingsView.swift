//
//  AppSettingsView.swift
//  Airwaytracker
//
//  The Settings screen. To add a new group of settings (for example a paid
//  "Premium" section), put it in SettingsExtraSections.swift instead of here.
//

import SwiftUI
import UserNotifications
import FirebaseAuth

struct AppSettingsView: View {

    // Home airport (re-read when the picker saves)
    @AppStorage(SettingsKeys.homeAirportCode) private var homeAirportCode = HomeAirport.bangor.code

    // Units
    @AppStorage(SettingsKeys.altitudeUnit) private var altitudeUnit = AltitudeUnit.feet
    @AppStorage(SettingsKeys.speedUnit) private var speedUnit = SpeedUnit.knots
    @AppStorage(SettingsKeys.distanceUnit) private var distanceUnit = DistanceUnit.nauticalMiles
    @AppStorage(SettingsKeys.temperatureUnit) private var temperatureUnit = TemperatureUnit.fahrenheit

    // Alerts
    @AppStorage(SettingsKeys.flightAlertsEnabled) private var flightAlertsEnabled = true
    @AppStorage(SettingsKeys.emergencyAlertsEnabled) private var emergencyAlertsEnabled = true
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined

    // Appearance & weather
    @AppStorage(SettingsKeys.darkMode) private var darkMode = false
    @AppStorage(SettingsKeys.useAviationWeather) private var useAviationWeather = false

    // Privacy
    @AppStorage(SettingsKeys.crashReportsEnabled) private var crashReportsEnabled = true

    // Onboarding
    @AppStorage(SettingsKeys.onboardingCompleted) private var onboardingCompleted = false

    // Offline data
    @State private var offlineBytes: Int64 = 0
    @State private var showClearConfirmation = false

    // Account
    @State private var showLogoutConfirmation = false
    @State private var confirmDeletePrompt = false
    @State private var showPasswordPrompt = false
    @State private var password = ""
    @State private var isDeleting = false
    @State private var accountStatus: String?

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            homeAirportSection
            unitsSection
            alertsSection
            appearanceSection
            offlineSection

            // Room for new sections (paid features, etc.).
            SettingsExtraSections()

            privacySection
            accountSection
            aboutSection

            #if DEBUG
            Section("Developer") {
                NavigationLink("Live Activity Debug") {
                    LiveActivityDiagnosticsView()
                }
            }
            #endif
        }
        .appScreenBackground()
        .navigationTitle("Settings")
        .task { await refreshNotificationStatus() }
        .onAppear { offlineBytes = OfflineCache.bytesUsed }
        .onChange(of: scenePhase) { _, phase in
            // Coming back from the iOS Settings app after allowing notifications.
            if phase == .active { Task { await refreshNotificationStatus() } }
        }
        .onChange(of: crashReportsEnabled) { _, enabled in
            CrashReporting.isEnabled = enabled
        }
        .confirmationDialog(
            "Are you sure you want to log out?",
            isPresented: $showLogoutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Log Out", role: .destructive) {
                try? Auth.auth().signOut()
            }
            Button("Cancel", role: .cancel) { }
        }
        .confirmationDialog(
            "Delete your account?",
            isPresented: $confirmDeletePrompt,
            titleVisibility: .visible
        ) {
            Button("Yes, Delete Account", role: .destructive) {
                showPasswordPrompt = true
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This permanently deletes your account, tracked and shared flights, followers and flashcards. It can't be undone.")
        }
        .confirmationDialog(
            "Clear saved offline data?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) {
                OfflineCache.clearAll()
                offlineBytes = OfflineCache.bytesUsed
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Saved weather, photos and map pieces will download again next time you're online. Your settings and tracked flights stay.")
        }
        .sheet(isPresented: $showPasswordPrompt) {
            deletePasswordSheet
        }
    }

    // MARK: - Sections

    private var homeAirportSection: some View {
        Section {
            NavigationLink {
                HomeAirportPicker()
            } label: {
                HStack {
                    Label("Home Airport", systemImage: "house.fill")
                    Spacer()
                    Text(homeAirportCode)
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("The live map opens here and the Home screen shows its weather.")
        }
    }

    private var unitsSection: some View {
        Section("Units") {
            Picker("Altitude", selection: $altitudeUnit) {
                ForEach(AltitudeUnit.allCases) { Text(localizing: $0.label).tag($0) }
            }
            Picker("Speed", selection: $speedUnit) {
                ForEach(SpeedUnit.allCases) { Text(localizing: $0.label).tag($0) }
            }
            Picker("Distance", selection: $distanceUnit) {
                ForEach(DistanceUnit.allCases) { Text(localizing: $0.label).tag($0) }
            }
            Picker("Temperature", selection: $temperatureUnit) {
                ForEach(TemperatureUnit.allCases) { Text(localizing: $0.label).tag($0) }
            }
        }
    }

    private var alertsSection: some View {
        Section {
            if notificationStatus == .denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    Label("Notifications are off. Turn them on in iOS Settings", systemImage: "bell.slash.fill")
                        .foregroundStyle(.orange)
                }
            } else if notificationStatus == .notDetermined {
                Button {
                    Task {
                        _ = try? await UNUserNotificationCenter.current()
                            .requestAuthorization(options: [.alert, .sound, .badge])
                        await refreshNotificationStatus()
                    }
                } label: {
                    Label("Allow Notifications", systemImage: "bell.badge.fill")
                }
            }

            Toggle(isOn: $flightAlertsEnabled) {
                Label("Flight alerts", systemImage: "airplane.departure")
            }
            Toggle(isOn: $emergencyAlertsEnabled) {
                Label("Emergency squawk alerts", systemImage: "exclamationmark.triangle.fill")
            }
        } header: {
            Text("Alerts")
        } footer: {
            Text("Flight alerts tell you when a flight you track takes off, lands, is delayed or is canceled. Emergency alerts buzz when a plane near you on the map squawks 7500, 7600 or 7700.")
        }
    }

    private var appearanceSection: some View {
        Section("Appearance & Weather") {
            Toggle("Always use Dark Mode", isOn: $darkMode)
            Toggle("Aviation-style weather (METAR)", isOn: $useAviationWeather)
        }
    }

    private var offlineSection: some View {
        Section {
            HStack {
                Text("Saved on this phone")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: offlineBytes, countStyle: .file))
                    .foregroundStyle(.secondary)
            }
            Button("Clear Saved Data", role: .destructive) {
                showClearConfirmation = true
            }
        } header: {
            Text("Offline Data")
        } footer: {
            Text("The app keeps the last flight board, weather and plane photos so it still works with poor signal.")
        }
    }

    private var privacySection: some View {
        Section {
            Toggle("Send crash reports", isOn: $crashReportsEnabled)
            NavigationLink("Privacy Policy") {
                PrivacyPolicyView()
            }
            NavigationLink("Data Sources") {
                DataSourcesView()
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Crash reports help fix problems. They contain technical details only, never your name, email or location.")
        }
    }

    private var accountSection: some View {
        Section("Account") {
            Button("Reset Password") {
                guard let email = Auth.auth().currentUser?.email else { return }
                Auth.auth().sendPasswordReset(withEmail: email) { error in
                    accountStatus = error.map { SignInMessages.text(for: $0) }
                        ?? "Password reset email sent to \(email)"
                }
            }

            Button("Log Out", role: .destructive) {
                showLogoutConfirmation = true
            }

            Button("Delete Account", role: .destructive) {
                confirmDeletePrompt = true
            }

            if let status = accountStatus {
                Text(localizing: status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var aboutSection: some View {
        Section("About") {
            HStack {
                Text("Version")
                Spacer()
                Text(Self.versionText)
                    .foregroundStyle(.secondary)
            }
            Button("Show Welcome Screens Again") {
                onboardingCompleted = false
            }
        }
    }

    // MARK: - Delete account

    private var deletePasswordSheet: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                } footer: {
                    Text("Enter your password to confirm. Everything saved in your account is deleted.")
                }

                if let status = accountStatus {
                    Text(localizing: status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button(role: .destructive) {
                        Task { await deleteAccount() }
                    } label: {
                        if isDeleting {
                            ProgressView()
                        } else {
                            Text("Delete Account")
                        }
                    }
                    .disabled(password.isEmpty || isDeleting)
                }
            }
            .appScreenBackground()
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        showPasswordPrompt = false
                        password = ""
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    @MainActor
    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await AccountDeletion.deleteAccount(password: password)
            password = ""
            accountStatus = "Account deleted"
            showPasswordPrompt = false
        } catch {
            accountStatus = SignInMessages.text(for: error)
        }
    }

    // MARK: - Helpers

    @MainActor
    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
    }

    static var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
