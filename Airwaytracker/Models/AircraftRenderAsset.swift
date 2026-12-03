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

    static let default2D = AircraftVisualCalibration(
        aircraftType: "DEFAULT",
        assetName: "default_aircraft_icon",
        assetKind: .sfSymbol2D,
        noseDirectionAtZeroDegrees: 45,
        extraYawCorrectionDegrees: 0
    )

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
        "american_e175": AircraftVisualCalibration(
            aircraftType: "E175",
            assetName: "american_e175",
            assetKind: .custom3D,
            noseDirectionAtZeroDegrees: 90,
            extraYawCorrectionDegrees: 0
        )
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

enum AircraftRenderAsset: String, Hashable {
    case americanE175

    var modelName: String {
        switch self {
        case .americanE175:
            return "american_e175"
        }
    }

    var fileExtension: String {
        switch self {
        case .americanE175:
            return "usdc"
        }
    }

    var bundleSubdirectory: String {
        switch self {
        case .americanE175:
            return "Models/Aircraft/American_E175"
        }
    }

    /// Legacy radians hook kept for older callers; map rendering uses visualCalibration.
    var yawCorrectionRadians: Float {
        switch self {
        case .americanE175:
            return 0
        }
    }

    /// Scale for map marker use. Tune after testing on a real device.
    var defaultScale: Float {
        switch self {
        case .americanE175:
            return 0.043
        }
    }

    var prefersHighVisibilityMaterials: Bool {
        switch self {
        case .americanE175:
            return true
        }
    }

    var visualCalibration: AircraftVisualCalibration {
        AircraftVisualCalibrationStore.calibration(for: modelName)
    }

    var accessibilityLabel: String {
        switch self {
        case .americanE175:
            return "American Airlines Embraer 175 aircraft"
        }
    }
}

extension Aircraft {
    var renderAsset: AircraftRenderAsset? {
        let callsignText = normalizedCallsign(callsign) ?? ""
        let operatorText = operatorName?.uppercased() ?? ""

        let aircraftText = [
            typeCode,
            typeDescription
        ]
        .compactMap { $0?.lowercased() }
        .joined(separator: " ")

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
            operatorText.contains("FRONTIER")
        let hasAmericanCallsign =
            callsignText.hasPrefix("AAL") ||
            callsignText.hasPrefix("PDT") ||
            callsignText.hasPrefix("ENY") ||
            callsignText.hasPrefix("JIA") ||
            callsignText.hasPrefix("PSA")
        let isAmerican =
            hasExplicitAmericanOperator ||
            (!hasDifferentMajorOperator && hasAmericanCallsign)

        let isE175 =
            aircraftText.contains("e175") ||
            aircraftText.contains("e75l") ||
            aircraftText.contains("e75s") ||
            aircraftText.contains("e-175") ||
            aircraftText.contains("embraer 175") ||
            aircraftText.contains("erj-175") ||
            aircraftText.contains("emb175")

        return isAmerican && isE175 ? .americanE175 : nil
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
