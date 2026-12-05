//
//  AppTheme.swift
//  Airwaytracker
//
//  Shared colors, spacing and card styles so every screen looks like the same app.
//  Use AppBackground() behind a screen, .glassCard() for panels, SectionHeader for
//  titles and StatusPill for short statuses.
//

import SwiftUI

enum AppTheme {
    // Night-sky palette used by the main screens.
    static let backgroundTop = Color(red: 0.02, green: 0.05, blue: 0.13)
    static let backgroundBottom = Color(red: 0.04, green: 0.17, blue: 0.36)

    static let accent = Color(red: 0.38, green: 0.64, blue: 1.0)
    static let positive = Color(red: 0.30, green: 0.82, blue: 0.55)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.28)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.42)

    static let primaryText = Color.white
    static let secondaryText = Color.white.opacity(0.68)
    static let tertiaryText = Color.white.opacity(0.45)

    static let cardFill = Color.white.opacity(0.08)
    static let cardStroke = Color.white.opacity(0.12)
    static let cardCornerRadius: CGFloat = 18

    static let screenPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 24
}

/// Full-screen gradient used behind the main screens.
struct AppBackground: View {
    var body: some View {
        LinearGradient(
            colors: [AppTheme.backgroundTop, AppTheme.backgroundBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

private struct GlassCardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .fill(AppTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1)
            )
    }
}

extension View {
    /// Translucent rounded panel used for every card on the dark screens.
    func glassCard(padding: CGFloat = 16) -> some View {
        modifier(GlassCardModifier(padding: padding))
    }
}

/// Section title with an optional icon and trailing accessory (e.g. "See all").
struct SectionHeader<Trailing: View>: View {
    let title: String
    var systemImage: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
            }
            Text(localizing: title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.primaryText)
            Spacer()
            trailing()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = { EmptyView() }
    }
}

/// Small colored capsule for statuses like "ON TIME" or "VFR".
struct StatusPill: View {
    let text: String
    var color: Color = AppTheme.accent

    var body: some View {
        Text(localizing: text)
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Inline banner for errors or "showing old data" notes.
struct InlineNotice: View {
    let text: String
    var systemImage: String = "exclamationmark.triangle.fill"
    var color: Color = AppTheme.warning

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
            Text(localizing: text)
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension Date {
    /// "just now", "4 min ago", "2 hr ago".
    func relativeAgeText(now: Date = Date()) -> String {
        let seconds = Int(max(0, now.timeIntervalSince(self)))
        if seconds < 45 { return "just now" }
        if seconds < 3600 { return "\(max(1, seconds / 60)) min ago" }
        let hours = seconds / 3600
        return hours == 1 ? "1 hr ago" : "\(hours) hr ago"
    }
}

// MARK: - Localization

extension Text {
    /// Shows a string that was built in code (titles passed into helpers like
    /// `SectionHeader` or `infoRow`) in the user's language when
    /// Localizable.xcstrings has a translation for it, and as-is otherwise.
    /// `Text(someString)` never looks strings up, so use this for UI labels.
    init(localizing string: String) {
        self.init(LocalizedStringKey(string))
    }
}
