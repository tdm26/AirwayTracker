# Languages and accessibility

## How translations work

The app uses Xcode String Catalogs (`.xcstrings`). There is one per target:

| File | What it covers |
| --- | --- |
| `Airwaytracker/Localizable.xcstrings` | Every screen in the iPhone app |
| `Airwaytracker/InfoPlist.xcstrings` | The camera and location permission prompts |
| `FlightLiveActivityExtension/Localizable.xcstrings` | Live Activity, Dynamic Island and the Next Arrivals widget |
| `AirwaytrackerWatch/Localizable.xcstrings` | Apple Watch app |

English is the source language. Spanish (`es`) is the first translation.

## Adding a new string

1. Write the English text right in SwiftUI, for example `Text("Turnaround time")`,
   `Button("Start")`, `.navigationTitle("Ramp")` or `.accessibilityLabel("Start timer")`.
2. Build once in Xcode. Xcode adds the new English text to the catalog by itself.
3. Open `Localizable.xcstrings`, pick **Spanish** on the left and type the translation.
   Rows that still need Spanish are marked as new and counted next to the language.

For text built in code and passed around as a `String` (titles handed to helpers like
`SectionHeader`, `StatusPill`, `infoRow`), show it with `Text(localizing: title)` instead
of `Text(title)`. Plain `Text(someString)` never looks anything up, so it always stays
in English. Add the English text to the catalog by hand in that case (the **+** button
in the catalog editor), because Xcode can only find literal text.

Counts ("1 card", "5 cards") use the catalog's **Vary by Plural** option instead of
`count == 1 ? ... : ...` in code.

Flight data from the airline board and live feeds (city names, remarks like
"11:17P") is not translated. Common board words (ON TIME, LANDED, CANCELLED, DELAYED,
BOARDING ...) are in the catalog so the status pills show in Spanish.

## Adding another language

In Xcode: project **Airwaytracker** > **Info** > **Localizations** > **+**, then pick
the language. It appears as a new column in every catalog.

## Testing

* **Spanish:** Product > Scheme > Edit Scheme > Run > Options > App Language: Spanish.
* **Large text:** Settings > Accessibility > Display & Text Size > Larger Text, or the
  Environment Overrides button in Xcode's debug bar. The app supports sizes up to AX3.
* **VoiceOver:** Settings > Accessibility > VoiceOver, or Xcode > Open Developer Tool >
  Accessibility Inspector.
* **Dark Mode:** Environment Overrides > Appearance, and the "Always use Dark Mode" switch
  in the app's Settings.

## Accessibility rules we follow

* Buttons that only show an icon get an `.accessibilityLabel("...")`.
* Purely decorative images get `.accessibilityHidden(true)`.
* Use text styles (`.font(.headline)`, `.font(.system(.title, design: .rounded))`)
  instead of fixed sizes (`.font(.system(size: 18))`), which never grow with the
  user's text size. Fixed sizes are fine for map markers and icons.
* Avoid fixed `frame(width:)` / `frame(height:)` around text. Use `minWidth`, or
  `@ScaledMetric` for a size that should grow with the text.
* On a white card (login, bag tag) force light colors with
  `.environment(\.colorScheme, .light)` so text stays dark in Dark Mode.
