//
//  SettingsExtraSections.swift
//  Airwaytracker
//
//  Extra sections for the Settings screen, shown between "Offline data" and
//  "Privacy". Add new rows here (for example a paid "Premium" section)
//  without touching the rest of SettingsView.
//
//  Keep anything paid switched off by default, so the free app always works
//  the same whether or not these sections exist.
//

import SwiftUI

struct SettingsExtraSections: View {
    var body: some View {
        // Airway Pro upgrade / restore rows. Shows nothing while
        // PaidTier.isEnabled is false, so the free app is unchanged.
        PaidTierSettingsSection()
    }
}
