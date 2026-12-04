//
//  AircraftRenderAsset.swift
//  Airwaytracker
//

import Foundation

enum AircraftAssetKind: String, Codable, Hashable {
    case default2D
    case sfSymbol2D
    case custom2D
    case custom3D
}

struct AircraftVisualCalibration: Codable, Hashable {
    let aircraftType: String
    let assetName: String
    let assetKind: AircraftAssetKind
    let noseDirectionAtZeroDegrees: Double
    let extraYawCorrectionDegrees: Double

    /// The SF Symbol "airplane" is drawn with its nose pointing right (east),
    /// so 90 here. (It used to say 45, which turned every 2D plane 45° the
    /// wrong way.)
    static let default2D = AircraftVisualCalibration(
        aircraftType: "DEFAULT",
        assetName: "default_aircraft_icon_v2",
        assetKind: .sfSymbol2D,
        noseDirectionAtZeroDegrees: 90,
        extraYawCorrectionDegrees: 0
    )

    /// A model file whose nose points right (+X) when loaded, the usual export.
    /// Change it in the app (Settings > Developer > Aircraft Direction
    /// Calibration) or in AircraftVisualCalibrations.json if a model is turned.
    static func bundled3D(type: String, assetName: String) -> AircraftVisualCalibration {
        AircraftVisualCalibration(
            aircraftType: type,
            assetName: assetName,
            assetKind: .custom3D,
            noseDirectionAtZeroDegrees: 90,
            extraYawCorrectionDegrees: 0
        )
    }

    func applyingUserOverrides() -> AircraftVisualCalibration {
        let defaults = UserDefaults.standard
        let noseKey = "aircraftCalibration.\(assetName).noseDirectionAtZeroDegrees"
        let correctionKey = "aircraftCalibration.\(assetName).extraYawCorrectionDegrees"

        let storedNose = defaults.object(forKey: noseKey) as? Double
        let storedCorrection = defaults.object(forKey: correctionKey) as? Double

        return AircraftVisualCalibration(
            aircraftType: aircraftType,
            assetName: assetName,
            assetKind: assetKind,
            noseDirectionAtZeroDegrees: storedNose ?? noseDirectionAtZeroDegrees,
            extraYawCorrectionDegrees: storedCorrection ?? extraYawCorrectionDegrees
        )
    }
}

enum AircraftVisualCalibrationStore {
    static let default2D = AircraftVisualCalibration.default2D

    static func calibration(for assetName: String) -> AircraftVisualCalibration {
        let configured = configuredCalibrations[assetName]
        ?? fallbackCalibrations[assetName]
        ?? .default2D

        return configured.applyingUserOverrides()
    }

    static func displayRotationDegrees(
        headingDegrees: Double,
        calibration: AircraftVisualCalibration,
        mapCameraHeadingDegrees: Double = 0
    ) -> Double {
        AircraftHeadingResolver.normalizeDegrees(
            headingDegrees
            - calibration.noseDirectionAtZeroDegrees
            + calibration.extraYawCorrectionDegrees
            - mapCameraHeadingDegrees
        )
    }

    static func saveOverride(assetName: String, noseDirectionAtZeroDegrees: Double) {
        UserDefaults.standard.set(
            AircraftHeadingResolver.normalizeDegrees(noseDirectionAtZeroDegrees),
            forKey: "aircraftCalibration.\(assetName).noseDirectionAtZeroDegrees"
        )
    }

    private static let configuredCalibrations: [String: AircraftVisualCalibration] = loadConfiguredCalibrations()

    private static let fallbackCalibrations: [String: AircraftVisualCalibration] = [
        AircraftVisualCalibration.default2D.assetName: .default2D,
        "american_e175": .bundled3D(type: "E175", assetName: "american_e175"),
        "american_e145": .bundled3D(type: "E145", assetName: "american_e145"),
        "american_crj700": .bundled3D(type: "CRJ700", assetName: "american_crj700"),
        "american_crj900": .bundled3D(type: "CRJ900", assetName: "american_crj900")
    ]

    private static func loadConfiguredCalibrations() -> [String: AircraftVisualCalibration] {
        let candidateURLs = [
            Bundle.main.url(forResource: "AircraftVisualCalibrations", withExtension: "json", subdirectory: "Models"),
            Bundle.main.url(forResource: "AircraftVisualCalibrations", withExtension: "json", subdirectory: "Resources/Models"),
            Bundle.main.url(forResource: "AircraftVisualCalibrations", withExtension: "json")
        ].compactMap { $0 }

        for url in candidateURLs {
            do {
                let data = try Data(contentsOf: url)
                let decoded = try JSONDecoder().decode(AircraftVisualCalibrationFile.self, from: data)
                let calibrations = decoded.aircraftVisualCalibrations.reduce(into: [String: AircraftVisualCalibration]()) {
                    $0[$1.assetName] = $1
                }

                if calibrations.isEmpty == false {
                    return calibrations
                }
            } catch {
                print("[AircraftCalibration] Failed to load \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        return [:]
    }
}

private struct AircraftVisualCalibrationFile: Decodable {
    let aircraftVisualCalibrations: [AircraftVisualCalibration]
}

/// The American Airlines regional jets that can be drawn with your own 3D
/// model. Each one has its own folder in the app:
///
///     Airwaytracker/Resources/Models/Aircraft/American_E175/
///     Airwaytracker/Resources/Models/Aircraft/American_E145/
///     Airwaytracker/Resources/Models/Aircraft/American_CRJ700/
///     Airwaytracker/Resources/Models/Aircraft/American_CRJ900/
///
/// Put one model file (.usdz, .usdc, .usda or .scn) in a folder and that plane
/// type uses it. An empty folder is fine: the plane then gets the built-in
/// model of the right shape instead. See HOW_TO_ADD_3D_MODELS.md.
enum AircraftRenderAsset: String, Hashable, CaseIterable, Identifiable {
    case americanE175
    case americanE145
    case americanCRJ700
    case americanCRJ900

    var id: String { rawValue }

    /// File name to look for first (any of `supportedExtensions`).
    var modelName: String {
        switch self {
        case .americanE175:   return "american_e175"
        case .americanE145:   return "american_e145"
        case .americanCRJ700: return "american_crj700"
        case .americanCRJ900: return "american_crj900"
        }
    }

    /// Folder inside the app bundle. The blue "Models" folder in Xcode is
    /// copied as-is, so this matches Resources/Models/... on disk.
    var bundleSubdirectory: String {
        switch self {
        case .americanE175:   return "Models/Aircraft/American_E175"
        case .americanE145:   return "Models/Aircraft/American_E145"
        case .americanCRJ700: return "Models/Aircraft/American_CRJ700"
        case .americanCRJ900: return "Models/Aircraft/American_CRJ900"
        }
    }

    /// Short name for settings screens.
    var displayName: String {
        switch self {
        case .americanE175:   return "E175"
        case .americanE145:   return "E145"
        case .americanCRJ700: return "CRJ700"
        case .americanCRJ900: return "CRJ900"
        }
    }

    /// Generated model used when no file is installed, and the shape the
    /// calibration preview falls back to.
    var fallbackBodyStyle: AircraftBodyStyle {
        switch self {
        case .americanE175:
            return .regionalJet
        case .americanE145, .americanCRJ700, .americanCRJ900:
            return .tailEngineJet
        }
    }

    /// File types SceneKit can open on iPhone, best first.
    static let supportedExtensions = ["usdz", "usdc", "usda", "scn"]

    /// The installed model file, or nil if this plane type has none yet.
    var modelURL: URL? {
        AircraftModelFileFinder.url(for: self)
    }

    var isInstalled: Bool { modelURL != nil }

    /// Legacy radians hook kept for older callers; map rendering uses visualCalibration.
    var yawCorrectionRadians: Float { 0 }

    /// Scale for map marker use. Tune after testing on a real device.
    var defaultScale: Float { 0.043 }

    /// True: repaint the model plain white with a colored tail so it stands
    /// out on the map. False (default): keep the model's own American paint.
    /// Switch it in Settings > Developer > Aircraft Direction Calibration.
    var prefersHighVisibilityMaterials: Bool {
        UserDefaults.standard.bool(forKey: "aircraftModel.\(modelName).plainPaint")
    }

    var visualCalibration: AircraftVisualCalibration {
        AircraftVisualCalibrationStore.calibration(for: modelName)
    }

    var accessibilityLabel: String {
        switch self {
        case .americanE175:   return "American Airlines Embraer 175 aircraft"
        case .americanE145:   return "American Airlines Embraer 145 aircraft"
        case .americanCRJ700: return "American Airlines CRJ700 aircraft"
        case .americanCRJ900: return "American Airlines CRJ900 aircraft"
        }
    }

    /// Which slot a plane's type fits, from its ICAO type code ("E75L",
    /// "CRJ9") or its description ("EMBRAER ERJ-145"). Airline is checked
    /// separately.
    static func matching(typeCode: String?, typeDescription: String?) -> AircraftRenderAsset? {
        let code = (typeCode ?? "")
            .uppercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let text = [typeCode, typeDescription]
            .compactMap { $0?.uppercased() }
            .joined(separator: " ")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")

        switch code {
        case "E75L", "E75S", "E175", "E170":
            return .americanE175
        case "E145", "E45X", "E135", "E140":
            return .americanE145
        case "CRJ7", "CRJ5", "CRJ700", "CRJ550":
            // The CRJ550 is a CRJ700 airframe with fewer seats.
            return .americanCRJ700
        case "CRJ9", "CRJ900":
            return .americanCRJ900
        default:
            break
        }

        if text.contains("E175") || text.contains("ERJ175") || text.contains("EMB175")
            || text.contains("EMBRAER175") || text.contains("E75L") || text.contains("E75S") {
            return .americanE175
        }
        if text.contains("E145") || text.contains("ERJ145") || text.contains("EMB145")
            || text.contains("EMBRAER145") || text.contains("E45X") {
            return .americanE145
        }
        if text.contains("CRJ900") || text.contains("CRJ9") || text.contains("CL6002D24") {
            return .americanCRJ900
        }
        if text.contains("CRJ700") || text.contains("CRJ550") || text.contains("CRJ7")
            || text.contains("CL6002C10") {
            return .americanCRJ700
        }
        return nil
    }
}

/// Finds the model file for each slot once and remembers the answer.
enum AircraftModelFileFinder {
    private static let lock = NSLock()
    private static var cache: [AircraftRenderAsset: URL?] = [:]

    static func url(for asset: AircraftRenderAsset) -> URL? {
        lock.lock()
        defer { lock.unlock() }

        if let known = cache[asset] {
            return known
        }
        let found = search(for: asset)
        cache[asset] = found
        if let found {
            print("[Aircraft3D] \(asset.displayName): using \(found.lastPathComponent)")
        } else {
            print("[Aircraft3D] \(asset.displayName): no model file yet, using the built-in shape")
        }
        return found
    }

    private static func search(for asset: AircraftRenderAsset) -> URL? {
        let bundle = Bundle.main

        // 1. The expected name, e.g. american_crj900.usdz, in its own folder.
        for ext in AircraftRenderAsset.supportedExtensions {
            if let url = bundle.url(forResource: asset.modelName, withExtension: ext, subdirectory: asset.bundleSubdirectory) {
                return url
            }
        }

        // 2. Any model file in that folder, whatever it's called.
        for ext in AircraftRenderAsset.supportedExtensions {
            let urls = bundle.urls(forResourcesWithExtension: ext, subdirectory: asset.bundleSubdirectory) ?? []
            if let url = urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).first {
                return url
            }
        }

        // 3. The expected name anywhere in the app (file added outside the folder).
        for ext in AircraftRenderAsset.supportedExtensions {
            if let url = bundle.url(forResource: asset.modelName, withExtension: ext) {
                return url
            }
        }
        return nil
    }
}

extension Aircraft {
    var renderAsset: AircraftRenderAsset? {
        let callsignText = normalizedCallsign(callsign) ?? ""
        let operatorText = operatorName?.uppercased() ?? ""

        let hasExplicitAmericanOperator =
            operatorText.contains("AMERICAN") ||
            operatorText.contains("PIEDMONT") ||
            operatorText.contains("ENVOY") ||
            operatorText.contains("PSA AIRLINES")
        let hasDifferentMajorOperator =
            operatorText.contains("UNITED") ||
            operatorText.contains("DELTA") ||
            operatorText.contains("SOUTHWEST") ||
            operatorText.contains("ALASKA") ||
            operatorText.contains("JETBLUE") ||
            operatorText.contains("SPIRIT") ||
            operatorText.contains("FRONTIER") ||
            operatorText.contains("ENDEAVOR") ||
            operatorText.contains("SKYWEST") ||
            operatorText.contains("MESA") ||
            operatorText.contains("AIR CANADA") ||
            operatorText.contains("JAZZ")
        let hasAmericanCallsign =
            callsignText.hasPrefix("AAL") ||
            callsignText.hasPrefix("PDT") ||
            callsignText.hasPrefix("ENY") ||
            callsignText.hasPrefix("JIA") ||
            callsignText.hasPrefix("PSA")
        let isAmerican =
            hasExplicitAmericanOperator ||
            (!hasDifferentMajorOperator && hasAmericanCallsign)

        guard isAmerican,
              let asset = AircraftRenderAsset.matching(typeCode: typeCode, typeDescription: typeDescription),
              asset.isInstalled
        else {
            return nil
        }
        return asset
    }


    var estimatedPitchDegrees: Double {
        guard
            let verticalRateFPM,
            let speedKnots,
            speedKnots > 20
        else {
            return 0
        }

        let verticalSpeedFeetPerSecond = verticalRateFPM / 60.0
        let groundSpeedFeetPerSecond = speedKnots * 1.68781
        let pitchRadians = atan(verticalSpeedFeetPerSecond / groundSpeedFeetPerSecond)
        let pitchDegrees = pitchRadians * 180.0 / .pi

        return max(-15, min(15, pitchDegrees))
    }

    var estimatedRollDegrees: Double {
        guard let headingChangeDegreesPerSecond else { return 0 }

        let roll = headingChangeDegreesPerSecond * 6.0
        return max(-25, min(25, roll))
    }
}
