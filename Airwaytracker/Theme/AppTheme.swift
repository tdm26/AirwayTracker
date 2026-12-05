//
//  AppTheme.swift
//  Airwaytracker
//
//  The app's design system: colors, type, spacing, corner radii and card styles,
//  so every screen looks like the same app.
//
//  Every color here follows Light and Dark Mode (and the "Always use Dark Mode"
//  setting): a daylight sky in Light Mode and the night sky in Dark Mode.
//
//  Use AppBackground() behind a screen, .glassCard() for panels, SectionHeader for
//  titles, StatusPill for short statuses and the styles in DesignComponents.swift
//  for buttons, empty screens and errors.
//

import SwiftUI
import UIKit

enum AppTheme {
    // MARK: Colors

    /// Background gradient. Daylight sky in Light Mode, night sky in Dark Mode.
    static let backgroundTop = Color(light: .init(red: 0.95, green: 0.97, blue: 1.00, alpha: 1),
                                     dark: .init(red: 0.02, green: 0.05, blue: 0.13, alpha: 1))
    static let backgroundBottom = Color(light: .init(red: 0.85, green: 0.91, blue: 0.99, alpha: 1),
                                        dark: .init(red: 0.04, green: 0.17, blue: 0.36, alpha: 1))

    /// Brand blue. Slightly deeper in Light Mode so it keeps its contrast on white.
    static let accent = Color(light: .init(red: 0.05, green: 0.42, blue: 0.90, alpha: 1),
                              dark: .init(red: 0.38, green: 0.64, blue: 1.00, alpha: 1))
    static let positive = Color(light: .init(red: 0.06, green: 0.56, blue: 0.31, alpha: 1),
                                dark: .init(red: 0.30, green: 0.82, blue: 0.55, alpha: 1))
    static let warning = Color(light: .init(red: 0.78, green: 0.45, blue: 0.00, alpha: 1),
                               dark: .init(red: 1.00, green: 0.72, blue: 0.28, alpha: 1))
    static let danger = Color(light: .init(red: 0.82, green: 0.16, blue: 0.20, alpha: 1),
                              dark: .init(red: 1.00, green: 0.42, blue: 0.42, alpha: 1))
    /// Violet used for "tracking" and friends' flights.
    static let highlight = Color(light: .init(red: 0.45, green: 0.30, blue: 0.90, alpha: 1),
                                 dark: .init(red: 0.66, green: 0.55, blue: 1.00, alpha: 1))

    static let primaryText = Color(light: .init(red: 0.05, green: 0.09, blue: 0.18, alpha: 1),
                                   dark: .white)
    static let secondaryText = Color(light: .init(red: 0.05, green: 0.09, blue: 0.18, alpha: 0.66),
                                     dark: .init(white: 1, alpha: 0.68))
    static let tertiaryText = Color(light: .init(red: 0.05, green: 0.09, blue: 0.18, alpha: 0.42),
                                    dark: .init(white: 1, alpha: 0.45))
    /// Text and icons on top of a solid accent/colored fill.
    static let onAccent = Color.white

    static let cardFill = Color(light: .init(white: 1, alpha: 0.82),
                                dark: .init(white: 1, alpha: 0.08))
    static let cardStroke = Color(light: .init(red: 0.05, green: 0.15, blue: 0.35, alpha: 0.09),
                                  dark: .init(white: 1, alpha: 0.12))
    /// Soft drop shadow under cards in Light Mode; none at night.
    static let cardShadow = Color(light: .init(red: 0.05, green: 0.15, blue: 0.35, alpha: 0.08),
                                  dark: .clear)
    /// Solid card for content that must stand out (a flash card, a sheet).
    static let elevatedFill = Color(light: .white,
                                    dark: .init(red: 0.09, green: 0.14, blue: 0.26, alpha: 1))
    /// Fill for chips, text fields and rows inside a card.
    static let subtleFill = Color(light: .init(red: 0.05, green: 0.15, blue: 0.35, alpha: 0.06),
                                  dark: .init(white: 1, alpha: 0.08))
    static let divider = Color(light: .init(red: 0.05, green: 0.15, blue: 0.35, alpha: 0.10),
                               dark: .init(white: 1, alpha: 0.10))

    // MARK: Shape and spacing

    static let cardCornerRadius: CGFloat = Radius.card
    static let screenPadding: CGFloat = Spacing.l
    static let sectionSpacing: CGFloat = Spacing.xl

    /// 4-point spacing scale. Use these instead of one-off numbers.
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let chip: CGFloat = 8
        static let control: CGFloat = 12
        static let card: CGFloat = 18
        static let hero: CGFloat = 24
    }

    // MARK: Type

    /// Text styles. All of them scale with the iPhone's Text Size setting.
    enum Typography {
        /// Big rounded numbers and screen headlines ("BGR", "3:54P").
        static let display = Font.system(.largeTitle, design: .rounded, weight: .bold)
        static let title = Font.system(.title2, design: .rounded, weight: .bold)
        static let sectionTitle = Font.system(.title3, design: .rounded, weight: .semibold)
        static let headline = Font.headline
        static let body = Font.subheadline
        static let caption = Font.caption
        /// Small all-caps labels such as the date line on Home.
        static let eyebrow = Font.caption.weight(.semibold)
        /// Flight times and countdowns: digits don't jump around as they change.
        static let time = Font.system(.title3, design: .rounded, weight: .bold).monospacedDigit()
        static let flightNumber = Font.system(.headline, design: .rounded, weight: .bold)
    }

    // MARK: Motion

    enum Motion {
        /// Default spring for expanding cards and toggles.
        static let spring = Animation.spring(response: 0.35, dampingFraction: 0.85)
        static let quick = Animation.easeOut(duration: 0.18)
    }
}

extension Color {
    /// A color that switches with Light and Dark Mode.
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

/// Full-screen gradient used behind the main screens, with a faint glow at the top.
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.backgroundTop, AppTheme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [AppTheme.accent.opacity(0.16), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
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
                    .shadow(color: AppTheme.cardShadow, radius: 10, x: 0, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1)
            )
    }
}

extension View {
    /// Translucent rounded panel used for every card.
    func glassCard(padding: CGFloat = 16) -> some View {
        modifier(GlassCardModifier(padding: padding))
    }

    /// The standard screen look: themed gradient behind the content, and a
    /// navigation bar whose title and buttons match it in Light and Dark Mode.
    func appScreenBackground() -> some View {
        background(AppBackground())
            .scrollContentBackground(.hidden)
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
                .font(AppTheme.Typography.sectionTitle)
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
