//
//  PaidTier.swift
//  Airwaytracker
//
//  The optional paid tier ("Airway Pro"), built with StoreKit 2.
//
//  It is SWITCHED OFF. While `PaidTier.isEnabled` is false:
//    • every feature is free and unlocked, exactly like before,
//    • the App Store is never contacted (no product loads, no listeners),
//    • no paywall, lock icon, "Pro" label or upgrade row is ever shown.
//
//  To turn it on later, see PAID_TIER.md at the top of the repo.
//

import Foundation
import StoreKit
import SwiftUI

// MARK: - The one switch

enum PaidTier {
    /// The only switch. Leave it `false` and the app behaves as if this file didn't exist.
    static let isEnabled = false

    /// Shown on the paywall.
    static let displayName = "Airway Pro"

    /// App Store Connect product IDs. Create these (an auto-renewable subscription
    /// group with a monthly and a yearly plan) before switching the tier on.
    static let monthlyProductID = "com.DataoWave.Airwaytracker.pro.monthly"
    static let yearlyProductID = "com.DataoWave.Airwaytracker.pro.yearly"

    static var allProductIDs: [String] { [yearlyProductID, monthlyProductID] }
}

// MARK: - What the paid tier covers

/// Features that *can* sit behind the paid tier. Remove a case (or return
/// `false` from `isPaid`) to keep a feature free even after the tier is on.
enum PaidFeature: String, CaseIterable, Identifiable {
    case rainRadar
    case flightHistoryReplay

    var id: String { rawValue }

    /// Whether this feature needs Pro once the tier is switched on.
    var isPaid: Bool {
        switch self {
        case .rainRadar: return true
        case .flightHistoryReplay: return true
        }
    }

    var title: String {
        switch self {
        case .rainRadar: return "Rain radar"
        case .flightHistoryReplay: return "Flight history and replay"
        }
    }

    var symbol: String {
        switch self {
        case .rainRadar: return "cloud.rain"
        case .flightHistoryReplay: return "clock.arrow.circlepath"
        }
    }

    var pitch: String {
        switch self {
        case .rainRadar: return "See live rain and storms over the map."
        case .flightHistoryReplay: return "Replay where a plane has been, with altitude and speed graphs."
        }
    }
}

// MARK: - Entitlements (the single check every gate uses)

@MainActor
final class Entitlements: ObservableObject {
    static let shared = Entitlements()

    /// True when the person has an active Pro purchase. Only meaningful when the tier is on.
    @Published private(set) var hasPro = false
    @Published private(set) var products: [Product] = []
    @Published private(set) var isLoadingProducts = false
    @Published var lastError: String?

    private var updatesTask: Task<Void, Never>?
    private var started = false

    private init() {}

    /// The check every gate uses. Always `true` while the tier is off.
    func isUnlocked(_ feature: PaidFeature) -> Bool {
        guard PaidTier.isEnabled, feature.isPaid else { return true }
        return hasPro
    }

    /// Call once at launch. Does nothing at all while the tier is off.
    func start() {
        guard PaidTier.isEnabled, !started else { return }
        started = true

        // Purchases made on another device, renewals, refunds, Ask to Buy approvals.
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }

        Task {
            await refreshEntitlements()
            await loadProducts()
        }
    }

    func loadProducts() async {
        guard PaidTier.isEnabled, products.isEmpty, !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            let loaded = try await Product.products(for: PaidTier.allProductIDs)
            products = loaded.sorted { $0.price > $1.price }
        } catch {
            lastError = "Couldn't reach the App Store. Try again in a moment."
        }
    }

    func refreshEntitlements() async {
        guard PaidTier.isEnabled else { return }
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  PaidTier.allProductIDs.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            if let expiry = transaction.expirationDate, expiry < Date() { continue }
            active = true
        }
        hasPro = active
    }

    func purchase(_ product: Product) async {
        guard PaidTier.isEnabled else { return }
        lastError = nil
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                } else {
                    lastError = "The App Store couldn't verify that purchase."
                }
                await refreshEntitlements()
            case .pending:
                lastError = "Your purchase is waiting for approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = "The purchase didn't go through. You haven't been charged."
        }
    }

    func restorePurchases() async {
        guard PaidTier.isEnabled else { return }
        lastError = nil
        do {
            try await AppStore.sync()
        } catch {
            lastError = "Couldn't restore purchases. Check you're signed in to the App Store."
        }
        await refreshEntitlements()
    }
}
