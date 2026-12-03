//
//  AircraftModelCache.swift
//  Airwaytracker
//

import Foundation
import Combine
import RealityKit

actor AircraftModelCache {
    static let shared = AircraftModelCache()

    private var cache: [AircraftRenderAsset: Entity] = [:]
    private var inFlight: [AircraftRenderAsset: Task<Entity, Error>] = [:]

    func entity(for asset: AircraftRenderAsset) async throws -> Entity {
        if let cached = cache[asset] {
            return cached
        }

        if let existingLoad = inFlight[asset] {
            return try await existingLoad.value
        }

        guard let url = Bundle.main.url(
            forResource: asset.modelName,
            withExtension: asset.fileExtension,
            subdirectory: asset.bundleSubdirectory
        ) else {
            throw AircraftModelLoadError.fileNotFound(asset.modelName)
        }

        let loadTask = Task<Entity, Error> {
            try await Self.loadEntity(from: url)
        }
        inFlight[asset] = loadTask

        do {
            let entity = try await loadTask.value
            cache[asset] = entity
            inFlight[asset] = nil
            return entity
        } catch {
            inFlight[asset] = nil
            throw error
        }
    }

    private static func loadEntity(from url: URL) async throws -> Entity {
        try await withCheckedThrowingContinuation { continuation in
            Task { @MainActor in
                var didResume = false
                var cancellable: AnyCancellable?

                cancellable = Entity.loadAsync(contentsOf: url)
                    .sink { completion in
                        if case .failure(let error) = completion, !didResume {
                            didResume = true
                            continuation.resume(throwing: error)
                        }

                        cancellable?.cancel()
                        cancellable = nil
                    } receiveValue: { entity in
                        guard !didResume else { return }
                        didResume = true
                        continuation.resume(returning: entity)
                    }
            }
        }
    }
}

enum AircraftModelLoadError: LocalizedError {
    case fileNotFound(String)

    var errorDescription: String? {
        switch self {
        case .fileNotFound(let modelName):
            return "Aircraft model file not found: \(modelName)"
        }
    }
}
