//
//  AircraftSpriteRenderer.swift
//  Airwaytracker
//
//  Planes are flat pictures that turn and tilt like real 3D planes. Each shape
//  was drawn in Blender from about 235 directions. For a plane's heading, climb
//  and bank, and the angle you look at it from, this works out which picture to
//  show and how far to turn it. Turning a picture covers one of the three ways
//  a plane can rotate exactly, so headings stay perfectly smooth on a flat map.
//
//  The pictures are gray plus "tail color here / accent color here" marks, and
//  are painted in the airline's colors the first time they're needed.
//

import CoreGraphics
import Foundation
import simd
import UIKit

// MARK: - Looking at a plane

/// Where the viewer is. All directions are x = right/east, y = up the
/// screen/north, z = toward the sky.
struct AircraftSpriteCamera {
    /// From the plane toward the viewer.
    let toViewer: SIMD3<Double>
    /// The top of the screen.
    let up: SIMD3<Double>
    /// The right edge of the screen.
    var right: SIMD3<Double> { simd_cross(up, toViewer) }

    /// The map camera. 0 = straight down, 60 = a strongly tilted map.
    static func map(pitchDegrees: Double) -> AircraftSpriteCamera {
        let tilt = max(0, min(85, pitchDegrees)) * .pi / 180
        return AircraftSpriteCamera(
            toViewer: SIMD3(0, -sin(tilt), cos(tilt)),
            up: SIMD3(0, cos(tilt), sin(tilt))
        )
    }

    /// Someone looking at the plane along `line` (from them to the plane;
    /// x east, y north, z up), holding the phone upright.
    static func looking(along line: SIMD3<Double>) -> AircraftSpriteCamera {
        let length = simd_length(line)
        guard length > 0 else { return .map(pitchDegrees: 0) }
        let toViewer = -line / length
        let sky = SIMD3<Double>(0, 0, 1)
        let flattened = sky - toViewer * simd_dot(sky, toViewer)
        let size = simd_length(flattened)
        // Straight overhead: any direction works as "up", use north.
        let up = size > 0.001 ? flattened / size : SIMD3<Double>(0, 1, 0)
        return AircraftSpriteCamera(toViewer: toViewer, up: up)
    }
}

/// Which picture to show for a plane in a certain pose, and how to turn it.
struct AircraftSpritePlacement: Equatable {
    /// Position in `AircraftSpriteSheet.rings`, then the step around that ring.
    let ring: Int
    let step: Int
    /// Pictures only cover the right side; the left side is a mirror image.
    let mirrored: Bool
    /// Clockwise turn after mirroring.
    let rotationDegrees: Double

    /// `heading` is relative to the top of the screen. Positive pitch is nose
    /// up and positive roll is right wing down. `rings` is (elevation, steps).
    init(
        headingDegrees: Double,
        pitchDegrees: Double,
        rollDegrees: Double,
        camera: AircraftSpriteCamera,
        rings: [(elevation: Double, steps: Int)]
    ) {
        let h = headingDegrees * .pi / 180
        let p = pitchDegrees * .pi / 180
        let r = rollDegrees * .pi / 180

        // The plane's own axes: nose, right wing and roof.
        let nose = SIMD3(sin(h) * cos(p), cos(h) * cos(p), sin(p))
        let levelWing = SIMD3(cos(h), -sin(h), 0)
        let levelRoof = simd_cross(levelWing, nose)
        let wing = levelWing * cos(r) - levelRoof * sin(r)
        let roof = levelRoof * cos(r) + levelWing * sin(r)

        // The viewer as seen from the plane: how high above its wings, and
        // how far around from its tail (0) past the right wing to its nose (180).
        let height = max(-1, min(1, simd_dot(roof, camera.toViewer)))
        let elevation = asin(height) * 180 / .pi
        let around = atan2(simd_dot(wing, camera.toViewer), -simd_dot(nose, camera.toViewer)) * 180 / .pi

        var best = 0
        for index in rings.indices where abs(rings[index].elevation - elevation) < abs(rings[best].elevation - elevation) {
            best = index
        }
        let steps = rings[best].steps
        ring = best
        mirrored = steps > 0 && around < 0
        step = steps > 0 ? Int((abs(around) / 180 * Double(steps)).rounded()) : 0

        // The picture's own "up", put back into the world, says how far to turn it.
        let e = rings[best].elevation * .pi / 180
        let a = (steps > 0 ? Double(step) / Double(steps) * .pi : 0) * (mirrored ? -1 : 1)
        let pictureUp = wing * (-sin(e) * sin(a)) + nose * (sin(e) * cos(a)) + roof * cos(e)
        rotationDegrees = atan2(simd_dot(pictureUp, camera.right), simd_dot(pictureUp, camera.up)) * 180 / .pi
    }
}

// MARK: - Picture files

/// One aircraft's pictures. The file format is described in
/// tools/aircraft_sprites/pack_sprites.py.
final class AircraftSpriteSheet {
    private struct Header: Decodable {
        let size: Int
        let rings: [[Int]]
        let plain: [[Int]]
        let gear: [[Int]?]
    }

    /// Shade, tail color, accent color and opacity, 0-255, each size x size.
    struct Planes {
        var shade: [UInt8]
        var tail: [UInt8]
        var accent: [UInt8]
        var alpha: [UInt8]

        init(count: Int) {
            shade = [UInt8](repeating: 0, count: count)
            tail = shade
            accent = shade
            alpha = shade
        }
    }

    let size: Int
    let rings: [(elevation: Double, steps: Int)]
    private let ringStart: [Int]
    private let plain: [[Int]]
    private let gear: [[Int]?]
    private let data: Data
    private let dataStart: Int

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count > 8, data.prefix(4) == Data("AWS1".utf8) else { return nil }
        let headerLength = (0..<4).reduce(0) { $0 | Int(data[data.startIndex + 4 + $1]) << (8 * $1) }
        guard data.count >= 8 + headerLength,
              let header = try? JSONDecoder().decode(Header.self, from: data.subdata(in: 8..<(8 + headerLength))),
              header.rings.allSatisfy({ $0.count == 2 }) else { return nil }

        var starts: [Int] = []
        var total = 0
        for ring in header.rings {
            starts.append(total)
            total += ring[1] + 1
        }
        guard total == header.plain.count, total == header.gear.count else { return nil }

        self.data = data
        dataStart = 8 + headerLength
        size = header.size
        rings = header.rings.map { (Double($0[0]), $0[1]) }
        ringStart = starts
        plain = header.plain
        gear = header.gear
    }

    func planes(ring: Int, step: Int, gearDown: Bool) -> Planes? {
        let index = ringStart[ring] + step
        guard plain.indices.contains(index) else { return nil }
        var planes = Planes(count: size * size)
        guard unpack(plain[index], into: &planes) else { return nil }
        if gearDown, let patch = gear[index] {
            _ = unpack(patch, into: &planes)
        }
        return planes
    }

    private func unpack(_ entry: [Int], into planes: inout Planes) -> Bool {
        guard entry.count == 6 else { return false }
        let start = dataStart + entry[0]
        let (x, y, width, height) = (entry[2], entry[3], entry[4], entry[5])
        guard start + entry[1] <= data.count, x + width <= size, y + height <= size,
              let raw = try? (data.subdata(in: start..<(start + entry[1])) as NSData).decompressed(using: .zlib) as Data,
              raw.count == width * height * 4 else { return false }

        raw.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func copy(_ plane: Int, _ target: inout [UInt8]) {
                target.withUnsafeMutableBufferPointer { out in
                    var source = plane * width * height
                    for row in 0..<height {
                        var value: UInt8 = 0
                        let line = (y + row) * size + x
                        for column in 0..<width {
                            value = value &+ bytes[source]
                            out[line + column] = value
                            source += 1
                        }
                    }
                }
            }
            copy(0, &planes.shade)
            copy(1, &planes.tail)
            copy(2, &planes.accent)
            copy(3, &planes.alpha)
        }
        return true
    }
}

// MARK: - Painting

enum AircraftSpritePainter {
    static func image(from planes: AircraftSpriteSheet.Planes, size: Int, livery: AircraftLivery) -> UIImage? {
        let body = SIMD3<Float>(livery.body)
        let tail = SIMD3<Float>(livery.tail)
        let accent = SIMD3<Float>(livery.accent)
        var pixels = [UInt8](repeating: 0, count: size * size * 4)

        pixels.withUnsafeMutableBufferPointer { out in
            for index in 0..<(size * size) where planes.alpha[index] > 0 {
                let shade = Float(planes.shade[index]) / 255
                let tailPart = Float(planes.tail[index]) / 255
                let accentPart = Float(planes.accent[index]) / 255
                let alpha = Float(planes.alpha[index]) / 255
                let base = body * max(0, 1 - tailPart - accentPart) + tail * tailPart + accent * accentPart
                let light = min(1, shade * 1.08)
                let shine = 0.9 * max(0, shade - 0.86)
                let color = simd_clamp(base * light + shine, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1)) * alpha * 255
                out[index * 4] = UInt8(color.x.rounded())
                out[index * 4 + 1] = UInt8(color.y.rounded())
                out[index * 4 + 2] = UInt8(color.z.rounded())
                out[index * 4 + 3] = planes.alpha[index]
            }
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: image)
    }
}

private extension SIMD3 where Scalar == Float {
    init(_ paint: AircraftPaint) {
        self.init(Float(paint.red), Float(paint.green), Float(paint.blue))
    }
}

// MARK: - Shared store

final class AircraftSpriteRenderer: @unchecked Sendable {
    static let shared = AircraftSpriteRenderer()

    private struct Key: Hashable {
        let model: AircraftModelDescriptor
        let ring: Int
        let step: Int
        let gearDown: Bool
    }

    private final class KeyBox: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? KeyBox)?.key == key }
    }

    private let lock = NSLock()
    private let cache = NSCache<KeyBox, UIImage>()
    /// nil = the file is missing or damaged, so don't try again.
    private var sheets: [AircraftShape: AircraftSpriteSheet?] = [:]

    private init() {
        cache.totalCostLimit = 48 * 1024 * 1024

        // Painted pictures can take tens of MB. Let them go when the app is
        // closed or iOS runs low on memory; they're repainted on demand.
        // (NSCache is thread-safe, and this object lives as long as the app,
        // so the observers never need removing.)
        let cache = self.cache
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.didReceiveMemoryWarningNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                cache.removeAllObjects()
            }
        }
    }

    /// The painted picture and how to place it, or nil if this shape has no file.
    func sprite(
        model: AircraftModelDescriptor,
        headingDegrees: Double,
        pitchDegrees: Double,
        rollDegrees: Double,
        camera: AircraftSpriteCamera,
        gearDown: Bool
    ) -> (image: UIImage, placement: AircraftSpritePlacement)? {
        lock.lock()
        defer { lock.unlock() }

        guard let sheet = sheet(for: model.shape) else { return nil }
        let placement = AircraftSpritePlacement(
            headingDegrees: headingDegrees,
            pitchDegrees: pitchDegrees,
            rollDegrees: rollDegrees,
            camera: camera,
            rings: sheet.rings
        )
        let box = KeyBox(Key(model: model, ring: placement.ring, step: placement.step, gearDown: gearDown))
        if let cached = cache.object(forKey: box) {
            return (cached, placement)
        }
        guard let planes = sheet.planes(ring: placement.ring, step: placement.step, gearDown: gearDown),
              let image = AircraftSpritePainter.image(from: planes, size: sheet.size, livery: model.livery) else {
            return nil
        }
        cache.setObject(image, forKey: box, cost: sheet.size * sheet.size * 4)
        return (image, placement)
    }

    private func sheet(for shape: AircraftShape) -> AircraftSpriteSheet? {
        if let known = sheets[shape] { return known }
        let url = Bundle.main.url(forResource: shape.rawValue, withExtension: "planes", subdirectory: "Models/AircraftSprites")
        let sheet = url.flatMap { AircraftSpriteSheet(url: $0) }
        if sheet == nil {
            print("[AircraftSprites] No pictures for \(shape.rawValue)")
        }
        sheets[shape] = .some(sheet)
        return sheet
    }
}
