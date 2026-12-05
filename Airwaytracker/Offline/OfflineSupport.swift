//
//  OfflineSupport.swift
//  Airwaytracker
//
//  Keeps the app useful on bad signal:
//  - NetworkMonitor knows when the phone is offline.
//  - OfflineCache saves the last good copy of downloaded data (weather etc.)
//    on the phone so screens aren't blank when a download fails.
//  - OfflineBanner tells the user they're looking at saved info.
//
//  The flight board already keeps its own saved copy (FlightFetcher), and
//  Firestore keeps tracked/shared flights offline by itself.
//

import Foundation
import Network
import SwiftUI
import UIKit

// MARK: - Network status

@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published private(set) var isOnline = true
    /// When the phone last went offline, for "since 3:42 PM".
    @Published private(set) var offlineSince: Date?

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "Airwaytracker.NetworkMonitor")
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.isOnline != online else { return }
                self.isOnline = online
                self.offlineSince = online ? nil : Date()
            }
        }
        monitor.start(queue: queue)
    }
}

// MARK: - Foreground / background

/// Whether the app is open on screen. The radar feed, rain radar and other
/// timers check it so nothing downloads while the phone is locked or another
/// app is in front, and they catch up as soon as the app is opened again.
@MainActor
final class AppActivity: ObservableObject {
    static let shared = AppActivity()

    @Published private(set) var isActive = true

    private var observers: [NSObjectProtocol] = []

    private init() {}

    /// Call once at launch.
    func start() {
        guard observers.isEmpty else { return }
        // A background launch (push notification) shouldn't start polling.
        isActive = UIApplication.shared.applicationState != .background

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppActivity.shared.setActive(true) }
        })
        // didEnterBackground, not willResignActive: pulling down Control
        // Center resigns active but the app is still on screen.
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppActivity.shared.setActive(false) }
        })
    }

    private func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
    }
}

// MARK: - Saved copies on the phone

/// Small file cache in the app's Caches folder. iOS may clear Caches when the
/// phone is very low on space, which is fine for this kind of data.
enum OfflineCache {

    private static var folder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("OfflineCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func fileURL(_ name: String) -> URL {
        let safe = name.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        return folder.appendingPathComponent(safe)
    }

    static func save(_ data: Data, as name: String) {
        do {
            try data.write(to: fileURL(name), options: .atomic)
        } catch {
            print("[OfflineCache] save \(name) failed:", error.localizedDescription)
        }
    }

    /// The saved data and when it was saved.
    static func load(_ name: String) -> (data: Data, savedAt: Date)? {
        let url = fileURL(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let savedAt = attributes?[.modificationDate] as? Date ?? .distantPast
        return (data, savedAt)
    }

    static func save<T: Encodable>(_ value: T, as name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        save(data, as: name)
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> (value: T, savedAt: Date)? {
        guard let saved = load(name),
              let value = try? JSONDecoder().decode(T.self, from: saved.data) else { return nil }
        return (value, saved.savedAt)
    }

    /// Bytes used by saved copies plus the shared download cache.
    static var bytesUsed: Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        let own = files.reduce(Int64(0)) { total, url in
            total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return own + Int64(URLCache.shared.currentDiskUsage)
    }

    /// Deletes every saved copy and the shared download cache (photos,
    /// radar tiles). Settings and tracked flights are not touched.
    static func clearAll() {
        try? FileManager.default.removeItem(at: folder)
        URLCache.shared.removeAllCachedResponses()
    }

    /// Bigger shared cache so plane photos and map tiles are still there on
    /// bad signal. Call once at launch.
    static func configureSharedURLCache() {
        URLCache.shared = URLCache(
            memoryCapacity: 20 * 1024 * 1024,
            diskCapacity: 150 * 1024 * 1024
        )
    }
}

// MARK: - Banner

/// "You're offline" strip shown at the top of a screen while there's no
/// connection.
struct OfflineBanner: View {
    @ObservedObject private var network = NetworkMonitor.shared

    var message = "You're offline. Showing the last saved info."

    var body: some View {
        content.animation(.easeInOut, value: network.isOnline)
    }

    @ViewBuilder
    private var content: some View {
        if !network.isOnline {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                Text(localizing: text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.warning.opacity(0.9), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }

    private var text: String {
        guard let since = network.offlineSince else { return message }
        return "\(message) Offline since \(since.formatted(date: .omitted, time: .shortened))."
    }
}

extension View {
    /// Adds the offline banner above this screen's content.
    func offlineBanner(_ message: String = "You're offline. Showing the last saved info.") -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            OfflineBanner(message: message)
        }
    }
}
