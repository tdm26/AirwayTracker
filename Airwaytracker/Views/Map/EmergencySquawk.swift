//
//  EmergencySquawk.swift
//  Airwaytracker
//
//  Emergency transponder codes (squawks) in plain language, the red ring
//  and banner the map shows for them, and the alert when one shows up.
//

import SwiftUI
import UIKit
import UserNotifications

/// The three emergency squawk codes every pilot and controller knows.
enum EmergencySquawk: String, CaseIterable {
    case hijack = "7500"
    case radioFailure = "7600"
    case general = "7700"

    /// Reads the transponder code first, then the ADS-B emergency status
    /// (the feeds send "general", "nordo", "unlawful", "minfuel", …).
    static func resolve(squawk: String?, emergencyStatus: String?) -> EmergencySquawk? {
        if let code = squawk?.trimmingCharacters(in: .whitespacesAndNewlines),
           let match = EmergencySquawk(rawValue: code) {
            return match
        }
        switch emergencyStatus?.lowercased() {
        case "unlawful": return .hijack
        case "nordo": return .radioFailure
        case "general", "lifeguard", "minfuel", "downed": return .general
        default: return nil
        }
    }

    var code: String { rawValue }

    /// Short name for badges and banners.
    var title: String {
        switch self {
        case .hijack: return "Hijack alert"
        case .radioFailure: return "Lost radio contact"
        case .general: return "Emergency"
        }
    }

    /// One sentence anyone can understand.
    var explanation: String {
        switch self {
        case .hijack:
            return "The crew set code 7500, which means unlawful interference. It is sometimes set by mistake, so treat it as unconfirmed."
        case .radioFailure:
            return "The crew set code 7600: their radio isn't working. They follow a standard plan to land, usually safely."
        case .general:
            return "The crew set code 7700, a general emergency, such as a medical, mechanical, or fuel problem. Controllers give them priority."
        }
    }

    var systemImage: String {
        switch self {
        case .hijack: return "exclamationmark.shield.fill"
        case .radioFailure: return "antenna.radiowaves.left.and.right.slash"
        case .general: return "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .radioFailure: return .orange
        case .hijack, .general: return .red
        }
    }
}

extension Aircraft {
    /// Set when the plane is squawking 7500, 7600 or 7700.
    var emergencySquawk: EmergencySquawk? {
        EmergencySquawk.resolve(squawk: squawk, emergencyStatus: emergency)
    }
}

// MARK: - Alerts

/// Buzzes the phone (and sends a notification when the app is in the
/// background) the first time a plane starts squawking an emergency code.
@MainActor
final class EmergencyAlertCenter {
    static let shared = EmergencyAlertCenter()

    /// Settings toggle key; alerts are on unless the user turns them off.
    static let enabledKey = "radar.emergencyAlertsEnabled"

    /// Don't alert again for the same plane and code for this long, so a code
    /// that flickers between feed refreshes doesn't buzz every 10 seconds.
    private let quietPeriod: TimeInterval = 30 * 60
    private var lastAlerted: [String: (code: EmergencySquawk, at: Date)] = [:]

    private var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func check(_ aircraft: [Aircraft], now: Date = Date()) {
        lastAlerted = lastAlerted.filter { now.timeIntervalSince($0.value.at) < quietPeriod }
        guard isEnabled else { return }

        for plane in aircraft {
            guard let code = plane.emergencySquawk else { continue }
            if let previous = lastAlerted[plane.icao24], previous.code == code { continue }
            lastAlerted[plane.icao24] = (code, now)
            alert(for: plane, code: code)
        }
    }

    private func alert(for plane: Aircraft, code: EmergencySquawk) {
        let name = plane.callsign ?? plane.registration ?? plane.icao24.uppercased()
        print("[Emergency] \(name) squawking \(code.code) (\(code.title))")

        UINotificationFeedbackGenerator().notificationOccurred(.warning)

        // In the foreground the red banner on the map is the alert.
        guard UIApplication.shared.applicationState != .active else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(code.title): \(name)"
        content.body = "Squawking \(code.code). \(code.explanation)"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "emergency-\(plane.icao24)-\(code.code)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Map pieces

/// Pulsing ring drawn behind a plane that is squawking an emergency code.
struct EmergencyPulseRing: View {
    let squawk: EmergencySquawk
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(squawk.color.opacity(pulsing ? 0 : 0.7), lineWidth: 3)
                .frame(width: 44, height: 44)
                .scaleEffect(pulsing ? 1.7 : 1)
            Circle()
                .fill(squawk.color.opacity(0.22))
                .frame(width: 46, height: 46)
            Circle()
                .strokeBorder(squawk.color, lineWidth: 2.5)
                .frame(width: 48, height: 48)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

/// Small "7700" tag shown on the plane itself.
struct EmergencyCodeTag: View {
    let squawk: EmergencySquawk

    var body: some View {
        Text(squawk.code)
            .font(.caption2.weight(.heavy).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(squawk.color, in: Capsule())
            .allowsHitTesting(false)
    }
}

/// Banner across the top of the map while a nearby plane is in an emergency.
struct EmergencyBanner: View {
    let aircraft: Aircraft
    let squawk: EmergencySquawk
    /// How many other planes are also squawking an emergency.
    let othersCount: Int
    let onShow: () -> Void
    let onDismiss: () -> Void

    private var name: String {
        aircraft.callsign ?? aircraft.registration ?? aircraft.icao24.uppercased()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: squawk.systemImage)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(squawk.title): \(name)")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                Text(othersCount > 0
                     ? "Squawking \(squawk.code) · \(othersCount) more nearby"
                     : "Squawking \(squawk.code)")
                    .font(.caption.weight(.semibold))
                    .opacity(0.9)
            }

            Spacer(minLength: 4)

            Button("Show", action: onShow)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white, in: Capsule())
                .foregroundStyle(squawk.color)
                .buttonStyle(.plain)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss emergency alert")
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(squawk.color.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: squawk.color.opacity(0.35), radius: 12, x: 0, y: 6)
        .accessibilityElement(children: .combine)
    }
}

/// Red box at the top of a plane's detail card explaining the code.
struct EmergencyDetailNotice: View {
    let squawk: EmergencySquawk

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: squawk.systemImage)
                .font(.subheadline)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(squawk.title) · Squawk \(squawk.code)")
                    .font(.caption.weight(.bold))
                Text(squawk.explanation)
                    .font(.caption2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(squawk.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
