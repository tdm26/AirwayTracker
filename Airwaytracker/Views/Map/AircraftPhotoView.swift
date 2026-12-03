//
//  AircraftPhotoView.swift
//  Airwaytracker
//
//  Shows a real photo of the tapped plane in its info card, from
//  Planespotters.net's free public photo API (no key needed). Their terms
//  ask that every photo shows the photographer's name and links back to the
//  photo's page on planespotters.net, so the photo always carries a
//  "© Name" credit and tapping it opens that page. Photos are shown as-is
//  (no cropping that cuts the credit, no long-term saving), and when a plane
//  has no photo the card simply shows nothing extra.
//

import Foundation
import SwiftUI

struct AircraftPhoto: Equatable {
    let imageURL: URL
    let pageURL: URL
    let photographer: String
}

@MainActor
final class AircraftPhotoService: ObservableObject {
    static let shared = AircraftPhotoService()

    @Published private(set) var photos: [String: AircraftPhoto] = [:]

    private var inFlight: Set<String> = []
    /// Planes with no photo, and when we last asked. Rechecked after a while.
    private var misses: [String: Date] = [:]
    private let missRetryInterval: TimeInterval = 6 * 60 * 60
    /// Keep memory small: a busy evening can see hundreds of planes.
    private let maxCachedPhotos = 200

    func photo(for icao24: String) -> AircraftPhoto? {
        photos[icao24.lowercased()]
    }

    func load(icao24: String, registration: String?) async {
        let key = icao24.lowercased()
        // Only real 6-character ICAO hex codes (feeds use "~xxxxxx" for others).
        guard key.count == 6, key.allSatisfy(\.isHexDigit) else { return }
        if photos[key] != nil || inFlight.contains(key) { return }
        if let missedAt = misses[key], Date().timeIntervalSince(missedAt) < missRetryInterval { return }

        inFlight.insert(key)
        defer { inFlight.remove(key) }

        var found = await fetch(path: "hex/\(key)")
        if found == nil,
           let registration = registration?.trimmingCharacters(in: .whitespacesAndNewlines),
           registration.count >= 3,
           let encoded = registration.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            found = await fetch(path: "reg/\(encoded)")
        }

        guard let found else {
            misses[key] = Date()
            print("[Photo] none for \(key)")
            return
        }

        if photos.count >= maxCachedPhotos {
            photos.removeAll(keepingCapacity: true)
        }
        photos[key] = found
        print("[Photo] \(key) by \(found.photographer)")
    }

    private func fetch(path: String) async -> AircraftPhoto? {
        guard let url = URL(string: "https://api.planespotters.net/pub/photos/\(path)") else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Airwaytracker iOS app", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(PlanespottersResponse.self, from: data)
            return decoded.photos?.lazy.compactMap(\.asPhoto).first
        } catch {
            print("[Photo] lookup failed for \(path): \(error.localizedDescription)")
            return nil
        }
    }
}

private struct PlanespottersResponse: Decodable {
    struct Image: Decodable {
        let src: String?
    }

    struct Photo: Decodable {
        let thumbnail: Image?
        let thumbnail_large: Image?
        let link: String?
        let photographer: String?

        var asPhoto: AircraftPhoto? {
            guard let src = thumbnail_large?.src ?? thumbnail?.src,
                  let imageURL = URL(string: src),
                  let link, let pageURL = URL(string: link) else { return nil }
            let name = photographer?.trimmingCharacters(in: .whitespacesAndNewlines)
            return AircraftPhoto(
                imageURL: imageURL,
                pageURL: pageURL,
                photographer: (name?.isEmpty == false ? name : nil) ?? "Planespotters.net"
            )
        }
    }

    let photos: [Photo]?
}

/// Small photo for the plane's info card. Shows nothing until a photo is
/// found, so planes without one keep the card exactly as before. The card
/// starts the lookup (an empty view can't run its own task).
struct AircraftPhotoView: View {
    let icao24: String

    @ObservedObject private var service = AircraftPhotoService.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if let photo = service.photo(for: icao24) {
                Button {
                    openURL(photo.pageURL)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        AsyncImage(url: photo.imageURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Color.secondary.opacity(0.15)
                            }
                        }
                        .frame(width: 96, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Text("© \(photo.photographer)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 96, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo of this plane by \(photo.photographer). Opens Planespotters.net")
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: service.photo(for: icao24))
    }
}
