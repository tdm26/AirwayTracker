//
//  DesignComponents.swift
//  Airwaytracker
//
//  Reusable pieces built on AppTheme: haptics, button styles, pressable cards,
//  and the loading / empty / error screens every list uses.
//

import SwiftUI
import UIKit

// MARK: - Haptics

/// Small taps that confirm an action. Respects the system "System Haptics" switch.
/// Safe to call from anywhere: the tap always runs on the main thread.
enum Haptics {
    /// Light tap: expanding a card, switching a tab.
    static func tap() {
        onMain { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    /// Picker or segment changed.
    static func selection() {
        onMain { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// Something good happened: started tracking, pinned a flight, plane landed.
    static func success() {
        onMain { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    static func warning() {
        onMain { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    static func error() {
        onMain { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    }

    private static func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            Task { @MainActor in work() }
        }
    }
}

// MARK: - Buttons

/// Filled, full-width button for the main action on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = AppTheme.accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(AppTheme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, AppTheme.Spacing.l)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .fill(color.gradient)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(AppTheme.Motion.quick, value: configuration.isPressed)
    }
}

/// Tinted button for secondary actions ("Try Again", "Share").
struct SecondaryButtonStyle: ButtonStyle {
    var color: Color = AppTheme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, AppTheme.Spacing.l)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .fill(color.opacity(configuration.isPressed ? 0.22 : 0.14))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(AppTheme.Motion.quick, value: configuration.isPressed)
    }
}

/// For whole cards that are buttons or navigation links: they dip slightly when
/// pressed so the tap feels physical. Use instead of `.buttonStyle(.plain)`.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(AppTheme.Motion.quick, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var appPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var appSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

extension ButtonStyle where Self == PressableCardStyle {
    static var pressableCard: PressableCardStyle { PressableCardStyle() }
}

// MARK: - Loading / empty / error screens

/// Centered spinner with a short line of text.
struct LoadingStateView: View {
    var message: String = "Loading…"

    var body: some View {
        VStack(spacing: AppTheme.Spacing.m) {
            ProgressView()
                .controlSize(.large)
                .tint(AppTheme.accent)
            Text(localizing: message)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(AppTheme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Friendly "nothing here" screen: an icon in a soft circle, a title, a line of
/// help, and an optional button. Used for empty lists and for errors.
struct EmptyStateView: View {
    let systemImage: String
    let title: String
    var message: String? = nil
    var tint: Color = AppTheme.accent
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: AppTheme.Spacing.l) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.12))
                    .frame(width: 96, height: 96)
                Circle()
                    .stroke(tint.opacity(0.18), lineWidth: 1)
                    .frame(width: 120, height: 120)
                Image(systemName: systemImage)
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(tint.gradient)
                    .symbolRenderingMode(.hierarchical)
            }
            .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .accessibilityHidden(true)

            VStack(spacing: AppTheme.Spacing.s) {
                Text(localizing: title)
                    .font(AppTheme.Typography.sectionTitle)
                    .foregroundStyle(AppTheme.primaryText)
                    .multilineTextAlignment(.center)
                if let message {
                    Text(localizing: message)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let actionTitle, let action {
                Button {
                    Haptics.tap()
                    action()
                } label: {
                    Text(localizing: actionTitle)
                }
                .buttonStyle(.appSecondary)
                .padding(.top, AppTheme.Spacing.xs)
            }
        }
        .padding(AppTheme.Spacing.xl)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { appeared = true }
        }
    }
}

/// Error version of EmptyStateView with a "Try Again" button. Shows a
/// no-connection message when the phone is offline.
struct ErrorStateView: View {
    var title: String = "Something went wrong"
    var message: String? = nil
    var isOffline: Bool = false
    var retry: (() -> Void)? = nil

    var body: some View {
        EmptyStateView(
            systemImage: isOffline ? "wifi.slash" : "exclamationmark.icloud",
            title: isOffline ? "You're offline" : title,
            message: isOffline ? "Check your connection, then try again." : message,
            tint: AppTheme.warning,
            actionTitle: retry == nil ? nil : "Try Again",
            action: retry
        )
    }
}

// MARK: - Small pieces

/// Rounded chip for short facts: aircraft type, tail number, gate.
struct InfoChip: View {
    let text: String
    var systemImage: String? = nil
    var color: Color = AppTheme.secondaryText
    var fill: Color = AppTheme.subtleFill

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2)
            }
            Text(text)
                .font(.caption2.weight(.bold))
        }
        .fixedSize()
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .foregroundStyle(color)
        .background(fill, in: Capsule())
    }
}

/// Section title used inside Lists (the board, settings): small, bold, themed.
struct ListSectionHeader: View {
    let title: String
    var systemImage: String? = nil
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(AppTheme.accent)
            }
            Text(localizing: title)
                .foregroundStyle(AppTheme.primaryText)
            if let count {
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AppTheme.subtleFill, in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .font(.system(.headline, design: .rounded, weight: .semibold))
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Pulsing dot for anything live (tracking, airborne).
struct LiveDot: View {
    var color: Color = AppTheme.positive
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .background(
                Circle()
                    .fill(color.opacity(0.45))
                    .scaleEffect(pulse ? 2.4 : 1)
                    .opacity(pulse ? 0 : 1)
            )
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                    pulse = true
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Motion

private struct AppearAnimationModifier: ViewModifier {
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(Double(order) * 0.05)) {
                    shown = true
                }
            }
    }
}

extension View {
    /// Fades and slides a card up into place the first time it appears. Cards
    /// with a higher `order` arrive a moment later, so a screen fills in top to
    /// bottom. Off when Reduce Motion is on.
    func appearAnimation(order: Int = 0) -> some View {
        modifier(AppearAnimationModifier(order: order))
    }
}
