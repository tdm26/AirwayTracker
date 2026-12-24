import Foundation
import XCTest
@testable import AppLogic

final class AircraftShapeTests: XCTestCase {
    private func shape(_ code: String?, _ description: String? = nil, category: String? = nil) -> AircraftShape {
        AircraftShape.resolve(typeCode: code, typeDescription: description, category: category)
    }

    func testTypeCodes() {
        let expected: [(String, AircraftShape)] = [
            ("E75L", .e175), ("CRJ9", .crj900), ("CRJ7", .crj700), ("B738", .b737), ("B38M", .b737), ("A21N", .a321),
            ("B77W", .b777), ("K35R", .kc135), ("C17", .c17), ("P8", .b737), ("C172", .lightHigh), ("C208", .lightHigh),
            ("C25A", .bizjet), ("GLF5", .bizjetLarge), ("BE20", .saab340), ("P28A", .lightLow), ("SR22", .lightLow),
            ("EC35", .helicopter), ("H60", .helicopter), ("F100", .md80)
        ]
        for (code, want) in expected { XCTAssertEqual(shape(code), want, code) }
    }

    func testDescriptionsWhenTheCodeIsMissing() {
        XCTAssertEqual(shape(nil, "BOEING 737-800"), .b737)
        XCTAssertEqual(shape(nil, "Embraer RJ145"), .e145)
        XCTAssertEqual(shape(nil, "EMBRAER ERJ-170-200"), .e175)
        XCTAssertEqual(shape(nil, "Canadair Regional Jet 900"), .crj900)
        XCTAssertEqual(shape(nil, nil, category: "A7"), .helicopter)
        XCTAssertEqual(shape(nil), .a320)
    }

    /// The name must not win over the code: "PUMA" holds "A330", "Hawker Hunter" is no business jet.
    func testNamesThatLookLikeOtherPlanes() {
        XCTAssertEqual(shape("PUMA", "AEROSPATIALE SA-330 Puma"), .helicopter)
        XCTAssertEqual(shape("HUNT", "HAWKER Hunter"), .fighter)
        XCTAssertEqual(shape("SB39", "SAAB 39 Gripen"), .fighter)
        XCTAssertEqual(shape("L159", "AERO L-159 Albatros 2"), .fighter)
    }

    func testMapScaleMatchesAppleMaps() {
        // Measured on a build check picture: 60 km up, 874 points tall, 6 km was 162 points.
        XCTAssertEqual(PlaneMapZoom.metersPerPoint(cameraDistance: 60_000, viewHeight: 874), 37, accuracy: 4)
        XCTAssertEqual(PlaneMapZoom.metersPerPoint(cameraDistance: 0, viewHeight: 874), 1)
        XCTAssertEqual(PlaneMapZoom.metersPerPoint(cameraDistance: 1_000, viewHeight: 0), 1)
    }

    func testPlanesFitTheMapAtEveryZoom() {
        for shape in AircraftShape.allCases {
            var last = Double.infinity
            for step in stride(from: -4.0, through: 14, by: 0.25) {
                let side = shape.mapSide(base: 66, metersPerPoint: pow(2, step))
                XCTAssertLessThanOrEqual(side, last, "\(shape) must not grow while zooming out")
                XCTAssertTrue((26...170).contains(side), "\(shape) is \(side) points wide")
                last = side
            }
        }
        // County view: the usual size. Whole region: smaller.
        XCTAssertEqual(AircraftShape.a320.mapSide(base: 66, metersPerPoint: 37), 66)
        XCTAssertEqual(AircraftShape.a320.mapSide(base: 66, metersPerPoint: 2_000), 40)
        // At the gate an E175 is as long as the real one: 31.7 m.
        XCTAssertEqual(AircraftShape.e175.mapSide(base: 66, metersPerPoint: 0.3) * 0.93 * 0.3, 31.7, accuracy: 0.5)
    }

    /// The Lock Screen shows no plane sooner than the wrong one.
    func testUnknownTypesStayUnknown() {
        XCTAssertNil(AircraftShape.known(typeCode: "", typeDescription: ""))
        XCTAssertNil(AircraftShape.known(typeCode: "Unknown", typeDescription: "Unknown"))
        for (type, want) in [("E175", AircraftShape.e175), ("CRJ700", .crj700), ("CRJ550", .crj700), ("A220", .a220), ("B39M", .b737)] {
            XCTAssertEqual(AircraftShape.known(typeCode: type, typeDescription: type), want, type)
        }
    }

    func testEveryShapeHasItsPictures() {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../Airwaytracker/Resources/Models/AircraftSprites")
            .standardizedFileURL
        for shape in AircraftShape.allCases {
            let file = folder.appendingPathComponent("\(shape.rawValue).planes")
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), shape.rawValue)
            let side = folder.appendingPathComponent("../../../../FlightLiveActivityExtension/Assets.xcassets/Planes/\(shape.rawValue).imageset").standardizedFileURL
            XCTAssertTrue(FileManager.default.fileExists(atPath: side.path), "\(shape.rawValue) side picture")
        }
    }
}
