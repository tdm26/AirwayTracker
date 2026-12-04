# Paid tier (Airway Pro): switched off

The app has a StoreKit 2 paid tier built in, but it is **off**. While it is off:

- Every feature is free, exactly as before.
- The app never talks to the App Store: no product loading, no purchase listener.
- No paywall, lock icon, "Pro" label or upgrade row appears anywhere.

## The switch

`Airwaytracker/PaidTier/PaidTier.swift`

```swift
static let isEnabled = false
```

That one line is the whole switch. Every gate in the app asks
`Entitlements.shared.isUnlocked(feature)`, which returns `true` whenever
`isEnabled` is `false`.

## What would be paid once it's on

Listed in `PaidFeature` in the same file:

| Feature | Where the gate is |
| --- | --- |
| Rain radar | The "Rain radar" switch in the map's Layers menu (`MapLayers.swift`) |
| Flight history and replay | The replay sheet (`.paidFeature(.flightHistoryReplay)` in `MapairplaneView.swift`) |

To keep one of these free after switching on, make its `isPaid` return `false`.
To make another screen paid, add a case to `PaidFeature` and put
`.paidFeature(.yourCase)` on that screen, or check
`Entitlements.shared.isUnlocked(.yourCase)` before showing a button.

## Turning it on later

1. **App Store Connect**: sign the Paid Applications agreement and add banking and tax info.
2. Create an auto-renewable subscription group (e.g. "Airway Pro") with two products:
   - `com.DataoWave.Airwaytracker.pro.monthly`
   - `com.DataoWave.Airwaytracker.pro.yearly`

   If you pick other IDs, change `monthlyProductID` / `yearlyProductID` in `PaidTier.swift`
   and in `Products.storekit`.
3. **Xcode**: on the Airwaytracker target, Signing & Capabilities, add **In-App Purchase**.
4. **Test locally**: Product > Scheme > Edit Scheme > Run > Options > StoreKit Configuration,
   pick `Products.storekit`. Purchases in the simulator are then free and instant.
   (Prices in that file are placeholders.)
5. Make sure Settings shows the upgrade rows: `Airwaytracker/Settings/SettingsExtraSections.swift`
   should render `PaidTierSettingsSection()` (it renders nothing while the tier is off, so it's
   safe to add any time).
6. Set `static let isEnabled = true`, run, and check: the Layers menu shows
   "Rain radar (Airway Pro)" with a lock, replay opens the paywall, and
   Settings has an "Airway Pro" section with Upgrade and Restore Purchases.
7. Before App Review: add links to your privacy policy and Terms of Use (EULA) on the
   paywall and in the App Store listing. Apple requires both for subscriptions.

To switch it off again at any time, set `isEnabled` back to `false`. Nobody loses
anything: all features simply become free again.
