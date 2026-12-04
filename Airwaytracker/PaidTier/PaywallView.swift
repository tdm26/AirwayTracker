//
//  PaywallView.swift
//  Airwaytracker
//
//  Paywall, gate and Settings row for the optional paid tier.
//  None of these show anything while `PaidTier.isEnabled` is false.
//

import StoreKit
import SwiftUI

// MARK: - Gate a whole screen

extension View {
    /// Shows this view as normal when `feature` is unlocked (always, while the
    /// paid tier is off). Otherwise shows the paywall in its place.
    func paidFeature(_ feature: PaidFeature) -> some View {
        modifier(PaidFeatureGate(feature: feature))
    }
}

@MainActor
private struct PaidFeatureGate: ViewModifier {
    let feature: PaidFeature
    @ObservedObject private var entitlements = Entitlements.shared

    func body(content: Content) -> some View {
        if entitlements.isUnlocked(feature) {
            content
        } else {
            PaywallView(highlight: feature)
        }
    }
}

// MARK: - Paywall

@MainActor
struct PaywallView: View {
    var highlight: PaidFeature?

    @ObservedObject private var entitlements = Entitlements.shared
    @Environment(\.dismiss) private var dismiss
    @State private var purchasingID: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(PaidTier.displayName)
                            .font(.largeTitle.bold())
                        if let highlight {
                            Text("\(highlight.title) is part of \(PaidTier.displayName).")
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(PaidFeature.allCases.filter(\.isPaid)) { feature in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: feature.symbol)
                                    .font(.title3)
                                    .frame(width: 28)
                                    .foregroundStyle(.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(feature.title).font(.headline)
                                    Text(feature.pitch).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if entitlements.isLoadingProducts && entitlements.products.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }

                    ForEach(entitlements.products, id: \.id) { product in
                        Button {
                            Task {
                                purchasingID = product.id
                                await entitlements.purchase(product)
                                purchasingID = nil
                                if entitlements.hasPro { dismiss() }
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(product.displayName).font(.headline)
                                    Text(product.description).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if purchasingID == product.id {
                                    ProgressView()
                                } else {
                                    Text(product.displayPrice).font(.headline)
                                }
                            }
                            .padding()
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .disabled(purchasingID != nil)
                    }

                    if let error = entitlements.lastError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }

                    Button("Restore Purchases") {
                        Task { await entitlements.restorePurchases() }
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)

                    Text("Subscriptions renew automatically until cancelled in your App Store account settings.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .task { await entitlements.loadProducts() }
    }
}

// MARK: - Settings row

/// Drop into any Form/List. Renders nothing while the paid tier is off.
@MainActor
struct PaidTierSettingsSection: View {
    @ObservedObject private var entitlements = Entitlements.shared
    @State private var showPaywall = false

    var body: some View {
        if PaidTier.isEnabled {
            Section(header: Text(PaidTier.displayName)) {
                if entitlements.hasPro {
                    Label("You have \(PaidTier.displayName)", systemImage: "checkmark.seal.fill")
                    Button("Manage Subscription") {
                        if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                            UIApplication.shared.open(url)
                        }
                    }
                } else {
                    Button("Upgrade to \(PaidTier.displayName)") { showPaywall = true }
                }
                Button("Restore Purchases") {
                    Task { await entitlements.restorePurchases() }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
        }
    }
}
