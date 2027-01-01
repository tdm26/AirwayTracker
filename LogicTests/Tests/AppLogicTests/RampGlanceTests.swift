import XCTest
@testable import AppLogic

final class RampGlanceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_131_600)

    private var glance: RampGlance {
        RampGlance(
            turns: [.init(id: UUID(), gateLabel: "Gate 3", onBlock: now, targetMinutes: 40)],
            arrivals: [
                .init(id: "a", label: "AA 1", origin: "PHL", gateLabel: nil, time: now.addingTimeInterval(-60)),
                .init(id: "b", label: "AA 2", origin: "DCA", gateLabel: "Gate 5", time: now.addingTimeInterval(600))
            ],
            generatedAt: now
        )
    }

    func testSurvivesTheTripToTheWatch() {
        let glance = glance
        XCTAssertEqual(RampGlance.decode(glance.encoded()), glance)
        XCTAssertNil(RampGlance.decode(Data()))
        XCTAssertNil(RampGlance.decode(nil))
    }

    func testLoadsACopySavedBeforeDeparturesWereAdded() {
        let old = #"{"turns":[],"arrivals":[{"id":"a","label":"AA 1","origin":"PHL","time":0}],"generatedAt":0}"#
        XCTAssertEqual(RampGlance.decode(Data(old.utf8))?.arrivals.first?.label, "AA 1")
    }

    func testLandedAircraftDropOff() {
        XCTAssertEqual(glance.upcoming(at: now).map(\.id), ["b"])
        XCTAssertEqual(glance.turns[0].targetEnd, now.addingTimeInterval(2400))
    }

    func testSameContentIgnoresWhenItWasMade() {
        let first = glance
        var second = first
        second.generatedAt = now.addingTimeInterval(60)
        XCTAssertTrue(first.hasSameContent(as: second))
        second.turns = []
        XCTAssertFalse(first.hasSameContent(as: second))
    }
}
