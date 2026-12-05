# Design system

Everything that sets the app's look lives in `Airwaytracker/Theme/`:

| File | What's in it |
| --- | --- |
| `AppTheme.swift` | Colors, spacing, corner radii, text styles, motion, `AppBackground`, `.glassCard()`, `SectionHeader`, `StatusPill`, `InlineNotice` |
| `DesignComponents.swift` | `Haptics`, button styles, `LoadingStateView`, `EmptyStateView`, `ErrorStateView`, `InfoChip`, `ListSectionHeader`, `LiveDot`, `.appearAnimation()` |
| `AirlineBranding.swift` | A color per airline (`AirlineBrand.lookup`) and `AirlineBadge` |

## Light and Dark Mode

Every `AppTheme` color has a Light and a Dark version: a daylight sky in Light Mode
and the night sky in Dark Mode. The "Always use Dark Mode" setting switches them too.
Use `AppTheme.primaryText` / `secondaryText` / `tertiaryText` for text on themed
screens instead of `.white` or `.secondary`. White is only for icons and text on a
solid colored fill (`AppTheme.onAccent`).

The sign-in screens are the exception: their form is frosted glass over the video, so
it is always drawn dark. The bag tag is always light, like a printed paper tag.

## Building a screen

```swift
ZStack {
    AppBackground()
    ScrollView {
        VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
            SectionHeader("Today", systemImage: "calendar")
            content.glassCard()
        }
        .padding(.horizontal, AppTheme.screenPadding)
    }
}
```

For a `Form` or `List`, add `.appScreenBackground()`.

- Main action: `.buttonStyle(.appPrimary)`. Secondary: `.buttonStyle(.appSecondary)`.
- A card that is a button or link: `.buttonStyle(.pressableCard)` (it dips when pressed).
- Nothing to show: `EmptyStateView(systemImage:title:message:actionTitle:action:)`.
- A load failed: `ErrorStateView(title:message:isOffline:retry:)`.
- Loading: `LoadingStateView(message:)`.

## Haptics

`Haptics.tap()` for small toggles, `Haptics.selection()` for pickers,
`Haptics.success()` when something good happens (tracking started, a tracked flight
lands, a refresh finishes), `Haptics.warning()` / `Haptics.error()` for problems.

## Motion

`.appearAnimation(order:)` fades and slides a card in the first time it appears.
All motion turns off when Reduce Motion is on.

## iPad and landscape

On iPad, Home becomes a split view: the dashboard on the left and the picked screen
on the right. The flight board and the live map sit side by side when the right pane
is at least 900 points wide. On iPhone in landscape, Home lays out in two columns.

## App icon

`tools/make_app_icon.py` draws the app icon (needs Python with Pillow):

```
python3 tools/make_app_icon.py Airwaytracker/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```
