//
//  AircraftSpriteRenderer.swift
//  Airwaytracker
//
//  Draws the planes on the radar map as real 3D models, the way a flight
//  simulator's outside view does. One offscreen SceneKit renderer is shared
//  by every marker: it poses the plane's model (heading relative to the map,
//  pitch, bank, gear) and points a camera at it from the same angle as the
//  map camera, then caches the picture. Rotating or tilting the map shows the
//  plane from the side, the front or straight down, and dozens of planes cost
//  no more than a few cached images instead of one live 3D view each.
//

import Metal
import SceneKit
import UIKit
import simd

/// One picture of one plane model in one pose, seen from one camera angle.
/// Angles are rounded so nearby poses share a cached image.
struct AircraftSpriteKey: Hashable {
    let model: AircraftModelDescriptor
    /// Heading relative to the screen: 0 = nose toward the top of the screen.
    let screenHeading: Int
    /// Camera elevation above the horizon: 90 = looking straight down.
    let cameraElevation: Int
    let pitch: Int
    let roll: Int
    let gearDown: Bool

    init(
        model: AircraftModelDescriptor,
        headingDegrees: Double,
        mapHeadingDegrees: Double,
        mapPitchDegrees: Double,
        pitchDegrees: Double,
        rollDegrees: Double,
        gearDown: Bool
    ) {
        self.model = model
        let screenHeading = AircraftHeadingResolver.normalizeDegrees(headingDegrees - mapHeadingDegrees)
        self.screenHeading = Self.bucket(screenHeading, step: 5) % 360
        // MapKit reports pitch as degrees away from straight down.
        let clampedMapPitch = max(0, min(75, mapPitchDegrees))
        self.cameraElevation = Self.bucket(90 - clampedMapPitch, step: 5)
        self.pitch = Self.bucket(max(-15, min(15, pitchDegrees)), step: 5)
        self.roll = Self.bucket(max(-25, min(25, rollDegrees)), step: 5)
        self.gearDown = gearDown
    }

    private static func bucket(_ value: Double, step: Double) -> Int {
        Int((value / step).rounded() * step)
    }
}

final class AircraftSpriteRenderer: @unchecked Sendable {
    static let shared = AircraftSpriteRenderer()

    /// Square output size in pixels. Markers draw at up to ~80pt.
    private static let pixelSize: CGFloat = 240
    /// Half the visible height, in model units (models are 1 unit long).
    private static let orthographicScale: Double = 0.62

    private let lock = NSLock()
    private let cache = NSCache<SpriteKeyBox, UIImage>()
    private let renderer: SCNRenderer?
    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let attitudeNode = SCNNode()
    private var templates: [AircraftModelDescriptor: SCNNode] = [:]
    private var mountedTemplate: SCNNode?

    private init() {
        cache.totalCostLimit = 64 * 1024 * 1024
        cache.countLimit = 600

        renderer = MTLCreateSystemDefaultDevice().map { SCNRenderer(device: $0, options: nil) }

        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(attitudeNode)

        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Self.orthographicScale
        camera.zNear = 0.01
        camera.zFar = 10
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 520
        ambient.light?.color = UIColor(white: 1, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        // Sun high and slightly behind the viewer so the top and the side
        // facing the camera are lit and the shape reads at every angle.
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 900
        sun.simdEulerAngles = SIMD3<Float>(-1.05, 0.45, 0)
        scene.rootNode.addChildNode(sun)

        renderer?.scene = scene
        renderer?.pointOfView = cameraNode
        renderer?.autoenablesDefaultLighting = false

        // The cached plane pictures can take tens of MB. Let them go when the
        // app is closed or iOS runs low on memory; they're redrawn on demand.
        // (NSCache is thread-safe, and the shared renderer lives for the app's
        // whole life, so the observers never need removing.)
        let cache = self.cache
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.didReceiveMemoryWarningNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                cache.removeAllObjects()
            }
        }
    }

    /// False when the device has no Metal renderer; markers fall back to 2D.
    var isAvailable: Bool { renderer != nil }

    func image(for key: AircraftSpriteKey) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }

        let box = SpriteKeyBox(key)
        if let cached = cache.object(forKey: box) {
            return cached
        }

        guard let renderer else { return nil }

        pose(for: key)
        let size = CGSize(width: Self.pixelSize, height: Self.pixelSize)
        let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
        let cost = Int(size.width * size.height * 4)
        cache.setObject(image, forKey: box, cost: cost)
        return image
    }

    // MARK: - Posing

    private func pose(for key: AircraftSpriteKey) {
        let template = template(for: key.model)
        if mountedTemplate !== template {
            mountedTemplate?.removeFromParentNode()
            attitudeNode.addChildNode(template)
            mountedTemplate = template
        }
        template.childNode(withName: ModelBuilder.gearNodeName, recursively: true)?.isHidden = !key.gearDown

        // World: -Z is the top of the screen (map "up"), +X right, +Y toward
        // the sky. Models are built nose toward -Z, so yaw turns them
        // clockwise (seen from above) by the screen heading.
        let yaw = simd_quatf(angle: -Self.radians(Double(key.screenHeading)), axis: SIMD3<Float>(0, 1, 0))
        let pitch = simd_quatf(angle: Self.radians(Double(key.pitch)), axis: SIMD3<Float>(1, 0, 0))
        // Positive roll = right bank = right wing (+X) down.
        let roll = simd_quatf(angle: -Self.radians(Double(key.roll)), axis: SIMD3<Float>(0, 0, 1))
        attitudeNode.simdOrientation = yaw * pitch * roll

        // Camera sits "south" of the plane (toward the bottom of the screen)
        // and looks at it from the map camera's elevation.
        let elevation = Self.radians(Double(key.cameraElevation))
        let distance: Float = 3
        cameraNode.simdPosition = SIMD3<Float>(0, distance * sin(elevation), distance * cos(elevation))
        cameraNode.simdLook(
            at: SIMD3<Float>(0, 0, 0),
            up: SIMD3<Float>(0, cos(elevation), -sin(elevation)),
            localFront: SCNNode.simdLocalFront
        )
    }

    private func template(for model: AircraftModelDescriptor) -> SCNNode {
        if let existing = templates[model] {
            return existing
        }

        let node: SCNNode
        if let asset = model.asset,
           let assetNode = ModelBuilder.bundledModel(
               asset: asset,
               noseDegrees: model.assetNoseDegrees,
               plainPaint: model.assetPlainPaint,
               livery: model.livery
           ) {
            node = assetNode
        } else {
            node = ModelBuilder.generatedModel(style: model.style, livery: model.livery)
        }

        templates[model] = node
        return node
    }

    private static func radians(_ degrees: Double) -> Float {
        Float(degrees * .pi / 180)
    }
}

private final class SpriteKeyBox: NSObject {
    let key: AircraftSpriteKey

    init(_ key: AircraftSpriteKey) {
        self.key = key
    }

    override var hash: Int { key.hashValue }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? SpriteKeyBox)?.key == key
    }
}

// MARK: - Models

/// Builds plane models 1 unit long, centered, nose toward -Z, up +Y.
private enum ModelBuilder {
    static let gearNodeName = "landingGear"

    private enum EngineLayout {
        case underWing(count: Int)
        case tail
        case wingProps
        case noseProp
    }

    private struct Shape {
        var radius: Float
        var span: Float
        var chord: Float
        var sweepDegrees: Float
        var wingZ: Float
        var wingY: Float
        var engines: EngineLayout
        var tTail: Bool
        var finHeight: Float
        var stabilizerSpan: Float
    }

    private static func shape(for style: AircraftBodyStyle) -> Shape {
        switch style {
        case .regionalJet:
            return Shape(radius: 0.055, span: 0.92, chord: 0.13, sweepDegrees: 24, wingZ: 0.02, wingY: -0.03,
                         engines: .underWing(count: 2), tTail: false, finHeight: 0.17, stabilizerSpan: 0.34)
        case .tailEngineJet:
            return Shape(radius: 0.05, span: 0.82, chord: 0.12, sweepDegrees: 24, wingZ: 0.04, wingY: -0.03,
                         engines: .tail, tTail: true, finHeight: 0.16, stabilizerSpan: 0.30)
        case .narrowbody:
            return Shape(radius: 0.055, span: 0.95, chord: 0.14, sweepDegrees: 25, wingZ: 0.0, wingY: -0.03,
                         engines: .underWing(count: 2), tTail: false, finHeight: 0.16, stabilizerSpan: 0.36)
        case .widebody:
            return Shape(radius: 0.065, span: 0.98, chord: 0.15, sweepDegrees: 30, wingZ: 0.0, wingY: -0.035,
                         engines: .underWing(count: 2), tTail: false, finHeight: 0.17, stabilizerSpan: 0.36)
        case .quadWidebody:
            return Shape(radius: 0.068, span: 0.98, chord: 0.16, sweepDegrees: 35, wingZ: 0.0, wingY: -0.035,
                         engines: .underWing(count: 4), tTail: false, finHeight: 0.17, stabilizerSpan: 0.36)
        case .turboprop:
            return Shape(radius: 0.05, span: 0.95, chord: 0.11, sweepDegrees: 2, wingZ: -0.05, wingY: 0.045,
                         engines: .wingProps, tTail: true, finHeight: 0.16, stabilizerSpan: 0.30)
        case .bizjet:
            return Shape(radius: 0.05, span: 0.85, chord: 0.13, sweepDegrees: 22, wingZ: 0.06, wingY: -0.03,
                         engines: .tail, tTail: true, finHeight: 0.16, stabilizerSpan: 0.28)
        case .lightProp:
            return Shape(radius: 0.06, span: 1.05, chord: 0.16, sweepDegrees: 0, wingZ: -0.12, wingY: 0.06,
                         engines: .noseProp, tTail: false, finHeight: 0.15, stabilizerSpan: 0.36)
        }
    }

    static func generatedModel(style: AircraftBodyStyle, livery: AircraftLivery) -> SCNNode {
        let s = shape(for: style)
        let root = SCNNode()

        let bodyMaterial = material(livery.body.uiColor)
        let tailMaterial = material(livery.tail.uiColor)
        let accentMaterial = material(livery.accent.uiColor)
        let darkMaterial = material(UIColor(white: 0.1, alpha: 1))
        let wingMaterial = material(livery.body.uiColor.blended(with: UIColor(white: 0.7, alpha: 1), amount: 0.3))

        // Fuselage
        let fuselage = SCNCapsule(capRadius: CGFloat(s.radius), height: 1)
        fuselage.radialSegmentCount = 24
        fuselage.materials = [bodyMaterial]
        let fuselageNode = SCNNode(geometry: fuselage)
        fuselageNode.simdEulerAngles = SIMD3<Float>(.pi / 2, 0, 0)
        root.addChildNode(fuselageNode)

        // Cheatline along the sides
        let stripe = SCNBox(width: CGFloat(s.radius * 2.04), height: CGFloat(s.radius * 0.2),
                            length: 0.72, chamferRadius: 0)
        stripe.materials = [accentMaterial]
        let stripeNode = SCNNode(geometry: stripe)
        stripeNode.simdPosition = SIMD3<Float>(0, -s.radius * 0.1, 0.02)
        root.addChildNode(stripeNode)

        // Cockpit windows, so the nose is easy to spot from any angle
        let windows = SCNBox(width: CGFloat(s.radius * 1.3), height: CGFloat(s.radius * 0.4),
                             length: CGFloat(s.radius * 1.0), chamferRadius: CGFloat(s.radius * 0.15))
        windows.materials = [darkMaterial]
        let windowsNode = SCNNode(geometry: windows)
        windowsNode.simdPosition = SIMD3<Float>(0, s.radius * 0.55, -0.5 + s.radius * 1.1)
        windowsNode.simdEulerAngles = SIMD3<Float>(-0.35, 0, 0)
        root.addChildNode(windowsNode)

        // Wings and tailplane
        addWingPair(to: root, span: s.span, chord: s.chord, thickness: 0.014,
                    sweepDegrees: s.sweepDegrees, z: s.wingZ, y: s.wingY, material: wingMaterial)

        let tailZ: Float = 0.36
        let finSweep: Float = 35 * .pi / 180
        let fin = SCNBox(width: 0.014, height: CGFloat(s.finHeight), length: 0.15, chamferRadius: 0.005)
        fin.materials = [tailMaterial]
        let finNode = SCNNode(geometry: fin)
        finNode.simdEulerAngles = SIMD3<Float>(finSweep, 0, 0)
        finNode.simdPosition = SIMD3<Float>(
            0,
            s.radius * 0.6 + s.finHeight / 2 * cos(finSweep),
            tailZ + s.finHeight / 2 * sin(finSweep)
        )
        root.addChildNode(finNode)

        let stabilizerY = s.tTail ? s.radius * 0.6 + s.finHeight * cos(finSweep) : s.radius * 0.1
        let stabilizerZ = s.tTail ? tailZ + s.finHeight * sin(finSweep) : tailZ + 0.06
        addWingPair(to: root, span: s.stabilizerSpan, chord: 0.085, thickness: 0.01,
                    sweepDegrees: s.sweepDegrees + 6, z: stabilizerZ, y: stabilizerY,
                    material: s.tTail ? tailMaterial : wingMaterial)

        // Engines / propellers
        let sweep = s.sweepDegrees * .pi / 180
        let halfSpan = s.span / 2
        switch s.engines {
        case .underWing(let count):
            let fractions: [Float] = count >= 4 ? [0.3, 0.6] : [0.34]
            let engineRadius = s.radius * (count >= 4 ? 0.5 : 0.58)
            for fraction in fractions {
                for side: Float in [-1, 1] {
                    let along = halfSpan * fraction
                    let position = SIMD3<Float>(
                        side * along * cos(sweep),
                        s.wingY - engineRadius * 1.05,
                        s.wingZ + along * sin(sweep) - s.chord * 0.45
                    )
                    addEngine(to: root, at: position, radius: engineRadius, length: 0.15,
                              material: accentMaterial, intakeMaterial: darkMaterial)
                }
            }
        case .tail:
            let engineRadius = s.radius * 0.5
            for side: Float in [-1, 1] {
                addEngine(to: root,
                          at: SIMD3<Float>(side * (s.radius + engineRadius * 0.95), s.radius * 0.3, 0.27),
                          radius: engineRadius, length: 0.14,
                          material: accentMaterial, intakeMaterial: darkMaterial)
            }
        case .wingProps:
            for side: Float in [-1, 1] {
                let along = halfSpan * 0.36
                let position = SIMD3<Float>(side * along, s.wingY - 0.012, s.wingZ - s.chord * 0.35)
                addEngine(to: root, at: position, radius: 0.026, length: 0.17,
                          material: bodyMaterial, intakeMaterial: darkMaterial)
                addPropeller(to: root, at: position + SIMD3<Float>(0, 0, -0.095), radius: 0.095)
            }
        case .noseProp:
            addPropeller(to: root, at: SIMD3<Float>(0, 0, -0.505), radius: 0.11)
        }

        // Landing gear (shown on the ground, at takeoff and on final)
        let gear = SCNNode()
        gear.name = gearNodeName
        let strutLength: Float = 0.05
        let gearPositions: [SIMD3<Float>] = [
            SIMD3<Float>(0, 0, -0.36),
            SIMD3<Float>(-s.radius * 0.9, 0, s.wingZ + 0.05),
            SIMD3<Float>(s.radius * 0.9, 0, s.wingZ + 0.05)
        ]
        for base in gearPositions {
            let strut = SCNCylinder(radius: 0.006, height: CGFloat(strutLength))
            strut.materials = [material(UIColor(white: 0.6, alpha: 1))]
            let strutNode = SCNNode(geometry: strut)
            strutNode.simdPosition = SIMD3<Float>(base.x, -s.radius - strutLength / 2 + 0.01, base.z)
            gear.addChildNode(strutNode)

            let wheel = SCNCylinder(radius: 0.02, height: 0.016)
            wheel.materials = [darkMaterial]
            let wheelNode = SCNNode(geometry: wheel)
            wheelNode.simdEulerAngles = SIMD3<Float>(0, 0, .pi / 2)
            wheelNode.simdPosition = SIMD3<Float>(base.x, -s.radius - strutLength + 0.005, base.z)
            gear.addChildNode(wheelNode)
        }
        root.addChildNode(gear)

        return root
    }

    /// Loads a bundled USD model, stands it upright, centers it, scales it to
    /// 1 unit long and turns its nose toward -Z using the saved calibration.
    static func bundledModel(
        asset: AircraftRenderAsset,
        noseDegrees: Int,
        plainPaint: Bool,
        livery: AircraftLivery
    ) -> SCNNode? {
        guard let url = asset.modelURL else {
            return nil
        }
        let loaded: SCNScene
        do {
            loaded = try SCNScene(url: url, options: nil)
        } catch {
            print("[Aircraft3D] Could not open \(url.lastPathComponent): \(error.localizedDescription). Using the built-in shape.")
            return nil
        }

        let content = SCNNode()
        for child in loaded.rootNode.childNodes {
            child.removeFromParentNode()
            content.addChildNode(child)
        }

        guard let bounds = boundingBox(of: content) else { return nil }
        let extent = bounds.max - bounds.min
        let center = (bounds.min + bounds.max) / 2
        content.simdPosition = -center

        // A plane is shortest top to bottom; make that axis +Y.
        let upright = SCNNode()
        upright.addChildNode(content)
        if extent.z < extent.x && extent.z < extent.y {
            upright.simdEulerAngles = SIMD3<Float>(-.pi / 2, 0, 0)
        } else if extent.x < extent.y && extent.x < extent.z {
            upright.simdEulerAngles = SIMD3<Float>(0, 0, .pi / 2)
        }

        let scaled = SCNNode()
        scaled.addChildNode(upright)
        let longest = max(extent.x, max(extent.y, extent.z))
        if longest > 0 {
            scaled.simdScale = SIMD3<Float>(repeating: 1 / longest)
        }

        // Calibration says which compass direction the nose points at rest
        // (90 = right). Turn it so the nose points up the screen (-Z).
        let calibrated = SCNNode()
        calibrated.addChildNode(scaled)
        calibrated.simdEulerAngles = SIMD3<Float>(0, Float(Double(noseDegrees) * .pi / 180), 0)

        if plainPaint {
            applyHighVisibilityMaterials(to: content, livery: livery)
        }

        return calibrated
    }

    // MARK: Parts

    private static func addWingPair(
        to parent: SCNNode,
        span: Float,
        chord: Float,
        thickness: Float,
        sweepDegrees: Float,
        z: Float,
        y: Float,
        material: SCNMaterial
    ) {
        let halfSpan = span / 2
        let sweep = sweepDegrees * .pi / 180
        for side: Float in [-1, 1] {
            let wing = SCNBox(width: CGFloat(halfSpan), height: CGFloat(thickness),
                              length: CGFloat(chord), chamferRadius: CGFloat(thickness * 0.4))
            wing.materials = [material]
            let node = SCNNode(geometry: wing)
            // Tips swept back (toward +Z).
            node.simdEulerAngles = SIMD3<Float>(0, -side * sweep, 0)
            node.simdPosition = SIMD3<Float>(
                side * halfSpan / 2 * cos(sweep),
                y,
                z + halfSpan / 2 * sin(sweep)
            )
            parent.addChildNode(node)
        }
    }

    private static func addEngine(
        to parent: SCNNode,
        at position: SIMD3<Float>,
        radius: Float,
        length: Float,
        material: SCNMaterial,
        intakeMaterial: SCNMaterial
    ) {
        let nacelle = SCNCylinder(radius: CGFloat(radius), height: CGFloat(length))
        nacelle.radialSegmentCount = 18
        nacelle.materials = [material]
        let node = SCNNode(geometry: nacelle)
        node.simdEulerAngles = SIMD3<Float>(.pi / 2, 0, 0)
        node.simdPosition = position
        parent.addChildNode(node)

        let intake = SCNCylinder(radius: CGFloat(radius * 0.82), height: 0.004)
        intake.materials = [intakeMaterial]
        let intakeNode = SCNNode(geometry: intake)
        intakeNode.simdEulerAngles = SIMD3<Float>(.pi / 2, 0, 0)
        intakeNode.simdPosition = position + SIMD3<Float>(0, 0, -length / 2 - 0.002)
        parent.addChildNode(intakeNode)
    }

    private static func addPropeller(to parent: SCNNode, at position: SIMD3<Float>, radius: Float) {
        let disc = SCNCylinder(radius: CGFloat(radius), height: 0.003)
        let discMaterial = material(UIColor(white: 0.35, alpha: 1))
        discMaterial.transparency = 0.35
        disc.materials = [discMaterial]
        let node = SCNNode(geometry: disc)
        node.simdEulerAngles = SIMD3<Float>(.pi / 2, 0, 0)
        node.simdPosition = position
        parent.addChildNode(node)
    }

    private static func material(_ color: UIColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = color
        material.specular.contents = UIColor(white: 0.55, alpha: 1)
        material.shininess = 0.35
        material.isDoubleSided = true
        return material
    }

    private static func boundingBox(of root: SCNNode) -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        var lower = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var upper = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var found = false

        root.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            let box = geometry.boundingBox
            let lo = SIMD3<Float>(box.min)
            let hi = SIMD3<Float>(box.max)
            for x in [lo.x, hi.x] {
                for y in [lo.y, hi.y] {
                    for z in [lo.z, hi.z] {
                        let point = node.simdConvertPosition(SIMD3<Float>(x, y, z), to: root)
                        lower = simd_min(lower, point)
                        upper = simd_max(upper, point)
                        found = true
                    }
                }
            }
        }

        return found ? (lower, upper) : nil
    }

    /// Same idea as the old RealityKit marker: repaint by part name so the
    /// model stays readable on any map style.
    private static func applyHighVisibilityMaterials(to root: SCNNode, livery: AircraftLivery) {
        let body = material(.white)
        let dark = material(UIColor(white: 0.08, alpha: 1))
        let accent = material(livery.tail.uiColor)

        root.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            let name = (node.name ?? "").lowercased()
            let chosen: SCNMaterial
            if name.contains("tail") || name.contains("fin") || name.contains("stripe") {
                chosen = accent
            } else if name.contains("window") || name.contains("wheel") || name.contains("tire")
                        || name.contains("gear") || name.contains("engine") {
                chosen = dark
            } else {
                chosen = body
            }
            geometry.materials = Array(repeating: chosen, count: max(geometry.materials.count, 1))
        }
    }
}

private extension UIColor {
    func blended(with other: UIColor, amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * amount,
            green: g1 + (g2 - g1) * amount,
            blue: b1 + (b2 - b1) * amount,
            alpha: a1 + (a2 - a1) * amount
        )
    }
}
