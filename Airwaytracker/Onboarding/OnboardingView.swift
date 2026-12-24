//
//  OnboardingView.swift
//  Airwaytracker
//
//  Welcome screens shown the first time the app opens: what the app does,
//  home airport, units, alerts and privacy. Everything picked here can be
//  changed later in Settings. "Show Welcome Screens Again" in Settings
//  brings these back.
//

import SwiftUI
import UserNotifications

struct OnboardingView: View {
    @AppStorage(SettingsKeys.onboardingCompleted) private var onboardingCompleted = false
    @AppStorage(SettingsKeys.homeAirportCode) private var homeAirportCode = HomeAirport.bangor.code
    @AppStorage(SettingsKeys.crashReportsEnabled) private var crashReportsEnabled = true

    @State private var step: Step = .welcome
    @State private var unitPreset: UnitPreset = .current
    @State private var notificationsAsked = false

    private enum Step: Int, CaseIterable {
        case welcome, homeAirport, units, alerts, privacy
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            page
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 32)
                        .frame(maxWidth: 560, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }

                    footer
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step != .welcome {
                        Button("Back") { move(by: -1) }
                            .foregroundStyle(.white)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if step != .privacy {
                        Button("Skip") { finish() }
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }

    // MARK: - Pages

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome: welcomePage
        case .homeAirport: homeAirportPage
        case .units: unitsPage
        case .alerts: alertsPage
        case .privacy: privacyPage
        }
    }

    private var welcomePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "airplane.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(AppTheme.accent)
                .accessibilityHidden(true)
            title("Welcome to Airwaytracker", "Live flights, planes overhead and airport weather in one place.")

            feature("list.bullet.rectangle.fill", "Arrivals and departures", "Today's board with gates, delays and countdowns.")
            feature("map.fill", "Live map", "See planes moving in real time, in 3D.")
            feature("bell.badge.fill", "Alerts", "Know when a flight takes off, lands or is delayed.")
            feature("person.badge.clock.fill", "Made for the ramp", "Your shift, turn timers and bag tags.")
            feature("wifi.slash", "Works on bad signal", "The last board and weather stay on your phone.")
        }
    }

    private var homeAirportPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Pick your home airport", "The live map opens here and the Home screen shows its weather.")

            NavigationLink {
                HomeAirportPicker()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "house.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HomeAirport.current.code)
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text(HomeAirport.current.name)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer()
                    Text("Change")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                .glassCard()
            }
            .buttonStyle(.plain)
            // Re-render when the picker saves a new airport.
            .id(homeAirportCode)
        }
    }

    private var unitsPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Choose your units", "You can fine-tune each one later in Settings.")

            ForEach(UnitPreset.allCases) { preset in
                Button {
                    unitPreset = preset
                    preset.apply()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: unitPreset == preset ? "largecircle.fill.circle" : "circle")
                            .font(.title3)
                            .foregroundStyle(unitPreset == preset ? AppTheme.accent : AppTheme.secondaryText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(localizing: preset.title)
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(localizing: preset.detail)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        Spacer()
                    }
                    .glassCard()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(unitPreset == preset ? .isSelected : [])
            }
        }
    }

    private var alertsPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.warning)
                .accessibilityHidden(true)
            title("Get flight alerts", "We'll let you know when a flight you track takes off, lands, gets delayed or is canceled. We never send ads.")

            if notificationsAsked {
                Label("All set. You can change this any time in Settings.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(AppTheme.positive)
            }
        }
    }

    private var privacyPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.positive)
                .accessibilityHidden(true)
            title("Your privacy", "We only keep what the app needs: your account and the flights you choose to track or share. We don't sell your data.")

            Toggle(isOn: $crashReportsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send crash reports")
                        .foregroundStyle(.white)
                    Text("Technical details only, to help fix problems.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .tint(AppTheme.accent)
            .glassCard()

            NavigationLink("Read the Privacy Policy") {
                PrivacyPolicyView()
            }
            .foregroundStyle(AppTheme.accent)
        }
    }

    // MARK: - Footer buttons

    private var footer: some View {
        VStack(spacing: 10) {
            switch step {
            case .alerts:
                primaryButton(notificationsAsked ? "Continue" : "Allow Notifications") {
                    if notificationsAsked {
                        move(by: 1)
                    } else {
                        requestNotifications()
                    }
                }
                if !notificationsAsked {
                    Button("Not Now") { move(by: 1) }
                        .foregroundStyle(AppTheme.secondaryText)
                }
            case .privacy:
                primaryButton("Get Started") { finish() }
            default:
                primaryButton("Continue") { move(by: 1) }
            }

            pageDots
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .padding(.top, 8)
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.rawValue) { s in
                Capsule()
                    .fill(s == step ? AppTheme.accent : Color.white.opacity(0.25))
                    .frame(width: s == step ? 18 : 6, height: 6)
            }
        }
        .padding(.top, 6)
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
    }

    // MARK: - Pieces

    private func title(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(localizing: title)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text(localizing: subtitle)
                .font(.body)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func feature(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(AppTheme.accent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(localizing: title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(localizing: detail)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(localizing: title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(.white)
        }
    }

    // MARK: - Actions

    private func move(by offset: Int) {
        guard let next = Step(rawValue: step.rawValue + offset) else { return }
        withAnimation(.easeInOut) { step = next }
    }

    private func requestNotifications() {
        Task { @MainActor in
            _ = try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            notificationsAsked = true
        }
    }

    private func finish() {
        CrashReporting.isEnabled = crashReportsEnabled
        onboardingCompleted = true
    }
}

// MARK: - Unit presets

private enum UnitPreset: String, CaseIterable, Identifiable {
    case aviation, usEveryday, metric

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aviation: return "Aviation"
        case .usEveryday: return "US everyday"
        case .metric: return "Metric"
        }
    }

    var detail: String {
        switch self {
        case .aviation: return "Feet, knots, nautical miles, °F"
        case .usEveryday: return "Feet, mph, miles, °F"
        case .metric: return "Meters, km/h, kilometers, °C"
        }
    }

    func apply() {
        let d = UserDefaults.standard
        switch self {
        case .aviation:
            d.set(AltitudeUnit.feet.rawValue, forKey: SettingsKeys.altitudeUnit)
            d.set(SpeedUnit.knots.rawValue, forKey: SettingsKeys.speedUnit)
            d.set(DistanceUnit.nauticalMiles.rawValue, forKey: SettingsKeys.distanceUnit)
            d.set(TemperatureUnit.fahrenheit.rawValue, forKey: SettingsKeys.temperatureUnit)
        case .usEveryday:
            d.set(AltitudeUnit.feet.rawValue, forKey: SettingsKeys.altitudeUnit)
            d.set(SpeedUnit.mph.rawValue, forKey: SettingsKeys.speedUnit)
            d.set(DistanceUnit.miles.rawValue, forKey: SettingsKeys.distanceUnit)
            d.set(TemperatureUnit.fahrenheit.rawValue, forKey: SettingsKeys.temperatureUnit)
        case .metric:
            d.set(AltitudeUnit.meters.rawValue, forKey: SettingsKeys.altitudeUnit)
            d.set(SpeedUnit.kmh.rawValue, forKey: SettingsKeys.speedUnit)
            d.set(DistanceUnit.kilometers.rawValue, forKey: SettingsKeys.distanceUnit)
            d.set(TemperatureUnit.celsius.rawValue, forKey: SettingsKeys.temperatureUnit)
        }
    }

    /// The preset matching the saved units, or Aviation.
    static var current: UnitPreset {
        switch (Units.speedUnit, Units.temperatureUnit) {
        case (.mph, _): return .usEveryday
        case (.kmh, _), (_, .celsius): return .metric
        default: return .aviation
        }
    }
}
