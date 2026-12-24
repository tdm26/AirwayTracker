import XCTest
@testable import AppLogic

final class BagTagNumberTests: XCTestCase {
    func testFullNumber() throws {
        let tag = try XCTUnwrap(BagTagNumber("7001855606"))
        XCTAssertEqual(tag.kind, .normal)
        XCTAssertEqual(tag.issuer?.code, "AA")
        XCTAssertEqual(tag.serial, "855606")
        XCTAssertEqual(tag.shortForm, "AA 855606")
    }

    func testKindsOfTag() {
        XCTAssertEqual(BagTagNumber("0006123456")?.kind, .interline)
        XCTAssertEqual(BagTagNumber("1006123456")?.kind, .fallback)
        XCTAssertEqual(BagTagNumber("2006123456")?.kind, .rush)
        XCTAssertEqual(BagTagNumber("9006123456")?.kind, .normal)
    }

    func testShortAndMixedForms() {
        let short = BagTagNumber("g4 123-456")
        XCTAssertEqual(short?.issuer?.name, "Allegiant")
        XCTAssertEqual(short?.serial, "123456")
        XCTAssertNil(short?.kind)
        XCTAssertEqual(BagTagNumber("AA7001855606"), BagTagNumber("7001 855606"))
    }

    func testUnknownAirlineStillReads() {
        let tag = BagTagNumber("0999123456")
        XCTAssertEqual(tag?.issuerNumber, "999")
        XCTAssertNil(tag?.issuer)
        XCTAssertNil(tag?.shortForm)
    }

    func testRejectsOtherText() {
        for text in ["", "855606", "70018556", "70018556061", "AA85560X", "1234567890123", "７００１８５５６０６"] {
            XCTAssertNil(BagTagNumber(text), text)
        }
    }

    func testAirlineListHasNoDuplicates() {
        XCTAssertEqual(Set(BagTagNumber.issuers.map(\.number)).count, BagTagNumber.issuers.count)
        XCTAssertEqual(Set(BagTagNumber.issuers.map(\.code)).count, BagTagNumber.issuers.count)
    }

    func testSignInMessages() {
        let wrong = NSError(domain: "FIRAuthErrorDomain", code: 17004)
        XCTAssertEqual(SignInMessages.text(for: wrong), "That email and password don't match an account.")
        XCTAssertEqual(SignInMessages.cleaned(" a@b.co \n"), "a@b.co")
    }
}
