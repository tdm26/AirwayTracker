//
//  SkyViewSensors.swift
//  Airwaytracker
//
//  Everything the "Look Up" sky view needs from the phone: the back camera,
//  where the phone is pointing (compass + gyro, true north), and where the
//  person is standing. Also the math that turns a plane's live position into
//  a spot on the camera picture.
//

import AVFoundation
import CoreLocation
import CoreMotion
import SwiftUI
import UIKit
import simd

// MARK: - Projection

/// Turns a plane's position into a point on screen.
///
/// Frames used:
/// - Reference frame (CoreMotion `.xTrueNorthZVertical`): x = true north,
///   y = west, z = up.
/// - Device frame: x = right edge of the phone (held upright), y = top edge,
///   z = out of the screen toward the person. The back camera looks along -z.
enum SkyProjection {
    private static let earthRadius = 6_371_000.0

    /// Plane offset from the viewer, in meters, in the reference frame.
    /// Includes the drop from the Earth's curve, which matters for low planes
    /// a long way off (about 430 m at 40 nm).
    static func offset(from viewer: CLLocation,
                       to coordinate: CLLocationCoordinate2D,
                       altitudeMeters: Double) -> SIMD3<Double> {
        let lat1 = viewer.coordinate.latitude * .pi / 180
        let dLat = (coordinate.latitude - viewer.coordinate.latitude) * .pi / 180
        var dLon = (coordinate.longitude - viewer.coordinate.longitude) * .pi / 180
        if dLon > .pi { dLon -= 2 * .pi }
        if dLon < -.pi { dLon += 2 * .pi }

        let north = dLat * earthRadius
        let east = dLon * earthRadius * cos(lat1)
        let ground = (north * north + east * east).squareRoot()
        let viewerAltitude = viewer.verticalAccuracy >= 0 ? viewer.altitude : 0
        let up = altitudeMeters - viewerAltitude - (ground * ground) / (2 * earthRadius)

        return SIMD3(north, -east, up)
    }

    /// Where a device-frame direction lands on screen.
    struct ScreenPlacement {
        /// Only meaningful when `isInFront` is true.
        let point: CGPoint
        let isInFront: Bool
        /// Which way to turn to find it: screen-space direction (x right, y down).
        let direction: CGVector
    }

    static func place(_ device: SIMD3<Double>,
                      orientation: UIInterfaceOrientation,
                      size: CGSize,
                      focalLength: Double) -> ScreenPlacement {
        // Device axes to screen axes for how the app is being held.
        let right: Double
        let up: Double
        switch orientation {
        case .portraitUpsideDown:
            right = -device.x; up = -device.y
        case .landscapeRight:      // home side on the right, top of phone on the left
            right = -device.y; up = device.x
        case .landscapeLeft:       // top of phone on the right
            right = device.y; up = -device.x
        default:
            right = device.x; up = device.y
        }

        let depth = -device.z
        let length = simd_length(device)
        let direction = CGVector(dx: right, dy: -up)

        // Ignore anything beside or behind the camera.
        guard length > 0, depth > length * 0.05 else {
            return ScreenPlacement(point: .zero, isInFront: false, direction: direction)
        }

        let point = CGPoint(
            x: size.width / 2 + focalLength * right / depth,
            y: size.height / 2 - focalLength * up / depth
        )
        return ScreenPlacement(point: point, isInFront: true, direction: direction)
    }

    /// Focal length in screen points for a camera picture that fills the screen
    /// (aspect fill), from the camera's field of view across its long side.
    static func focalLength(screen: CGSize,
                            fieldOfViewDegrees: Double,
                            imageAspect: Double) -> Double {
        let screenLong = max(screen.width, screen.height)
        let screenShort = min(screen.width, screen.height)
        let displayedLong = max(screenLong, screenShort * imageAspect)
        let halfAngle = max(fieldOfViewDegrees, 20) * .pi / 360
        return displayedLong / 2 / tan(halfAngle)
    }

    /// Compass direction the camera faces, 0 = north, 90 = east.
    static func cameraHeading(rotation: simd_double3x3) -> Double? {
        // Camera forward (-z) in the reference frame.
        let forward = rotation.transpose * SIMD3<Double>(0, 0, -1)
        let north = forward.x
        let east = -forward.y
        guard (north * north + east * east) > 0.01 else { return nil } // pointing straight up/down
        var degrees = atan2(east, north) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return degrees
    }

    static func compassName(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int(((degrees + 22.5).truncatingRemainder(dividingBy: 360)) / 45)
        return names[max(0, min(names.count - 1, index))]
    }
}

// MARK: - Phone heading and location

@MainActor
final class SkySensors: NSObject, ObservableObject {
    enum LocationState: Equatable {
        case waiting
        case denied
        case ready
    }

    /// Rotates a reference-frame vector into the device frame.
    @Published private(set) var rotation: simd_double3x3?
    @Published private(set) var location: CLLocation?
    @Published private(set) var locationState: LocationState = .waiting
    /// True while the compass is unreliable; labels may sit off to one side.
    @Published private(set) var needsCompassCalibration = false
    @Published private(set) var motionAvailable = true

    private let motion = CMMotionManager()
    private let locationManager = CLLocationManager()
    /// CoreMotion's matrix convention is checked against gravity at run time,
    /// so a transposed matrix can't send every label to the wrong side.
    private var useTransposedMatrix = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        locationManager.distanceFilter = 25
    }

    func start() {
        startMotion()
        startLocation()
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        locationManager.stopUpdatingLocation()
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable,
              CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) else {
            motionAvailable = false
            return
        }
        motionAvailable = true
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        // Lets iOS show its own "move your phone" compass calibration prompt.
        motion.showsDeviceMovementDisplay = true
        motion.startDeviceMotionUpdates(using: .xTrueNorthZVertical, to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            MainActor.assumeIsolated {
                self.ingest(data)
            }
        }
    }

    private func ingest(_ data: CMDeviceMotion) {
        let m = data.attitude.rotationMatrix
        let matrix = simd_double3x3(rows: [
            SIMD3(m.m11, m.m12, m.m13),
            SIMD3(m.m21, m.m22, m.m23),
            SIMD3(m.m31, m.m32, m.m33)
        ])

        // Gravity points down (-z in the reference frame). Whichever reading of
        // the matrix maps it onto the measured gravity is the right one.
        let gravity = SIMD3(data.gravity.x, data.gravity.y, data.gravity.z)
        let down = SIMD3<Double>(0, 0, -1)
        let directError = simd_length(matrix * down - gravity)
        let transposedError = simd_length(matrix.transpose * down - gravity)
        if abs(directError - transposedError) > 0.3 {
            useTransposedMatrix = transposedError < directError
        }

        rotation = useTransposedMatrix ? matrix.transpose : matrix

        let accuracy = data.magneticField.accuracy
        let uncalibrated = accuracy == .uncalibrated || accuracy == .low
        if uncalibrated != needsCompassCalibration {
            needsCompassCalibration = uncalibrated
        }
    }

    private func startLocation() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            locationState = .denied
        default:
            locationManager.startUpdatingLocation()
        }
    }

    fileprivate func authorizationChanged(_ status: CLAuthorizationStatus) {
        switch status {
        case .denied, .restricted:
            locationState = .denied
        case .authorizedAlways, .authorizedWhenInUse:
            if locationState == .denied { locationState = .waiting }
            locationManager.startUpdatingLocation()
        default:
            break
        }
    }

    fileprivate func received(_ newLocation: CLLocation) {
        guard newLocation.horizontalAccuracy >= 0, newLocation.horizontalAccuracy < 1_000 else { return }
        location = newLocation
        locationState = .ready
    }
}

extension SkySensors: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.received(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Keeps trying on its own; nothing to show beyond "finding your location".
    }
}

// MARK: - Camera

@MainActor
final class SkyCamera: ObservableObject {
    enum State: Equatable {
        case starting
        case running
        case denied
        case unavailable
    }

    @Published private(set) var state: State = .starting
    @Published private(set) var device: AVCaptureDevice?
    /// Horizontal (long side) field of view of the picture, in degrees.
    @Published private(set) var fieldOfViewDegrees: Double = 65
    /// Long side / short side of the camera picture.
    @Published private(set) var imageAspect: Double = 16.0 / 9.0

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "SkyCamera.session")
    private var isConfigured = false

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    if granted { self.configureAndRun() } else { self.state = .denied }
                }
            }
        default:
            state = .denied
        }
    }

    func stop() {
        let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configureAndRun() {
        let session = self.session
        let needsConfiguration = !isConfigured
        isConfigured = true

        sessionQueue.async {
            var camera: AVCaptureDevice?
            if needsConfiguration {
                session.beginConfiguration()
                session.sessionPreset = .high
                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                   let input = try? AVCaptureDeviceInput(device: device),
                   session.canAddInput(input) {
                    session.addInput(input)
                    camera = device
                }
                session.commitConfiguration()
            } else {
                camera = (session.inputs.first as? AVCaptureDeviceInput)?.device
            }

            guard let camera else {
                Task { @MainActor in self.state = .unavailable }
                return
            }

            if !session.isRunning { session.startRunning() }

            let fov = Double(camera.activeFormat.videoFieldOfView)
            let dimensions = CMVideoFormatDescriptionGetDimensions(camera.activeFormat.formatDescription)
            let long = Double(max(dimensions.width, dimensions.height))
            let short = Double(min(dimensions.width, dimensions.height))

            Task { @MainActor in
                self.device = camera
                if fov > 0 { self.fieldOfViewDegrees = fov }
                if short > 0 { self.imageAspect = long / short }
                self.state = .running
            }
        }
    }
}

/// Live camera picture, kept level with the horizon in any orientation.
struct SkyCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice?

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.attach(device: device)
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
        private var rotationObservation: NSKeyValueObservation?

        func attach(device: AVCaptureDevice?) {
            guard let device, rotationCoordinator?.device != device else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            rotationCoordinator = coordinator
            applyRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
            rotationObservation = coordinator.observe(
                \.videoRotationAngleForHorizonLevelPreview,
                options: [.new]
            ) { [weak self] coordinator, _ in
                let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { self?.applyRotation(angle) }
            }
        }

        private func applyRotation(_ angle: CGFloat) {
            guard let connection = previewLayer.connection,
                  connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }
}
