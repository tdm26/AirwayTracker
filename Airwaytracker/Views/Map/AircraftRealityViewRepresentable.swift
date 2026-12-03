//
//  AircraftRealityViewRepresentable.swift
//  Airwaytracker
//

import RealityKit
import SwiftUI
import UIKit

struct AircraftRealityViewRepresentable: UIViewRepresentable {
    let asset: AircraftRenderAsset
    let headingDegrees: Double
    let pitchDegrees: Double
    let rollDegrees: Double
    let mapHeadingDegrees: Double

    func makeUIView(context: Context) -> ARView {
        let view = ARView(
            frame: .zero,
            cameraMode: .nonAR,
            automaticallyConfigureSession: false
        )
        view.backgroundColor = .clear
        view.environment.background = .color(.clear)
        view.isUserInteractionEnabled = false

        context.coordinator.setupScene(in: view, asset: asset)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.updateRotation(
            headingDegrees: headingDegrees,
            pitchDegrees: pitchDegrees,
            rollDegrees: rollDegrees,
            mapHeadingDegrees: mapHeadingDegrees,
            asset: asset
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        private struct RotationState {
            var headingDegrees: Double
            var pitchDegrees: Double
            var rollDegrees: Double
            var mapHeadingDegrees: Double
        }

        private var aircraftEntity: Entity?
        private var anchorEntity: AnchorEntity?
        private var currentAsset: AircraftRenderAsset?
        private var rotationState = RotationState(
            headingDegrees: 0,
            pitchDegrees: 0,
            rollDegrees: 0,
            mapHeadingDegrees: 0
        )

        func setupScene(in view: ARView, asset: AircraftRenderAsset) {
            currentAsset = asset

            let anchor = AnchorEntity(world: .zero)
            view.scene.addAnchor(anchor)
            anchorEntity = anchor

            addCamera(to: anchor)
            addLight(to: anchor)
            loadModel(asset: asset, into: anchor)
        }

        func updateRotation(
            headingDegrees: Double,
            pitchDegrees: Double,
            rollDegrees: Double,
            mapHeadingDegrees: Double,
            asset: AircraftRenderAsset
        ) {
            rotationState = RotationState(
                headingDegrees: headingDegrees,
                pitchDegrees: pitchDegrees,
                rollDegrees: rollDegrees,
                mapHeadingDegrees: mapHeadingDegrees
            )

            if currentAsset != asset, let anchorEntity {
                aircraftEntity?.removeFromParent()
                aircraftEntity = nil
                currentAsset = asset
                loadModel(asset: asset, into: anchorEntity)
            }

            applyRotation(asset: asset)
        }

        private func addCamera(to anchor: AnchorEntity) {
            let camera = PerspectiveCamera()
            camera.camera.fieldOfViewInDegrees = 34
            camera.look(
                at: SIMD3<Float>(0, 0, 0),
                from: SIMD3<Float>(0, 0.02, 0.34),
                relativeTo: nil
            )
            anchor.addChild(camera)
        }

        private func addLight(to anchor: AnchorEntity) {
            let light = DirectionalLight()
            light.light.intensity = 2_500
            light.look(
                at: SIMD3<Float>(0, 0, 0),
                from: SIMD3<Float>(0.25, 0.45, 0.35),
                relativeTo: nil
            )
            anchor.addChild(light)
        }

        private func loadModel(asset: AircraftRenderAsset, into anchor: AnchorEntity) {
            Task { @MainActor [weak self, weak anchor] in
                do {
                    let entity = try await AircraftModelCache.shared.entity(for: asset)
                    let clone = entity.clone(recursive: true)
                    clone.scale = SIMD3<Float>(repeating: asset.defaultScale)
                    self?.applyHighVisibilityMaterials(to: clone, asset: asset)

                    anchor?.addChild(clone)
                    self?.aircraftEntity = clone
                    self?.applyRotation(asset: asset)
                } catch {
                    print("Failed to load aircraft model: \(error)")
                }
            }
        }

        private func applyRotation(asset: AircraftRenderAsset) {
            guard let aircraftEntity else { return }

            let visualRotationDegrees = AircraftVisualCalibrationStore.displayRotationDegrees(
                headingDegrees: rotationState.headingDegrees,
                calibration: asset.visualCalibration,
                mapCameraHeadingDegrees: rotationState.mapHeadingDegrees
            )
            let yaw = Float(visualRotationDegrees * .pi / 180.0)
            let pitch = Float(rotationState.pitchDegrees * .pi / 180.0)
            let roll = Float(rotationState.rollDegrees * .pi / 180.0)

            let yawRotation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            let pitchRotation = simd_quatf(angle: pitch, axis: SIMD3<Float>(1, 0, 0))
            let rollRotation = simd_quatf(angle: roll, axis: SIMD3<Float>(0, 0, 1))

            aircraftEntity.orientation = yawRotation * pitchRotation * rollRotation
        }

        private func applyHighVisibilityMaterials(to entity: Entity, asset: AircraftRenderAsset) {
            guard asset.prefersHighVisibilityMaterials else { return }

            let bodyMaterial = SimpleMaterial(
                color: .white,
                roughness: 0.34,
                isMetallic: false
            )
            let darkMaterial = SimpleMaterial(
                color: UIColor(white: 0.08, alpha: 1),
                roughness: 0.56,
                isMetallic: false
            )
            let accentMaterial = SimpleMaterial(
                color: UIColor(red: 0.02, green: 0.20, blue: 0.62, alpha: 1),
                roughness: 0.42,
                isMetallic: false
            )

            applyMaterials(
                to: entity,
                bodyMaterial: bodyMaterial,
                darkMaterial: darkMaterial,
                accentMaterial: accentMaterial
            )
        }

        private func applyMaterials(
            to entity: Entity,
            bodyMaterial: SimpleMaterial,
            darkMaterial: SimpleMaterial,
            accentMaterial: SimpleMaterial
        ) {
            if let modelEntity = entity as? ModelEntity,
               var model = modelEntity.model {
                let name = modelEntity.name.lowercased()
                let material: SimpleMaterial

                if name.contains("tail") || name.contains("fin") || name.contains("stripe") {
                    material = accentMaterial
                } else if name.contains("window") ||
                            name.contains("wheel") ||
                            name.contains("tire") ||
                            name.contains("gear") ||
                            name.contains("engine") {
                    material = darkMaterial
                } else {
                    material = bodyMaterial
                }

                model.materials = Array(repeating: material, count: max(model.materials.count, 1))
                modelEntity.model = model
            }

            for child in entity.children {
                applyMaterials(
                    to: child,
                    bodyMaterial: bodyMaterial,
                    darkMaterial: darkMaterial,
                    accentMaterial: accentMaterial
                )
            }
        }
    }
}
