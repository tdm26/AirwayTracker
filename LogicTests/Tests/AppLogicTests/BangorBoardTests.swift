import XCTest
@testable import AppLogic

/// Markup and wording from the airport pages on January 1, 2027. The delayed,
/// expected and arrived remarks come from Sarasota's copy of the same board.
final class BangorBoardTests: XCTestCase {
    private func page(_ rows: [(String, String, String)], arrivals: Bool = true) -> String {
        let body = rows.map { time, number, remark in
            """
            <tr class="rowOdd" tabindex="0">
              <td id="PHL" class="col1" tabindex="0" onclick="setCityFilter('PHL', 'Philadelphia Intl'); applyFilters()">Philadelphia Intl</td>
              <td class="col2"> \(time)</td>
              <td id="AA" class="col3" tabindex="0"><object data="AA_white.png" type='image/png'><img src="AA_white.png" alt="AA logo"></object></td>
              <td class="col4">\(number)</td>
              <td class="claim col5">\(number == "5898" ? "TBA" : "2")</td>
              <td class="col6"><div class="onTime">\(remark)</div></td>
            </tr>
            """
        }.joined()
        return #"<table id="\#(arrivals ? "arr" : "dep")Table"><tr class="headerRow"><th>Time</th></tr>\#(body)</table>"#
    }

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Bangor days as "day of month", in page order.
    private func days(_ rows: [(String, String, String)], at now: String) -> [Int] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return BangorBoard.rows(in: page(rows), writtenAt: date(now))!.map { calendar.component(.day, from: $0.day) }
    }

    func testReadsARow() throws {
        let html = page([("10:45 AM", "4470", "In Flight"), ("5:51 PM", "5898", "On Time")])
        let rows = try XCTUnwrap(BangorBoard.rows(in: html, writtenAt: date("2027-01-01T14:44:00Z")))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].airlineCode, "AA")
        XCTAssertEqual(rows[0].airportCode, "PHL")
        XCTAssertEqual(rows[0].city, "Philadelphia Intl")
        XCTAssertEqual(rows[0].time, "10:45A")
        XCTAssertEqual(rows[0].remarks, "IN FLIGHT")
        XCTAssertEqual(rows[0].bagOrGate, "2")
        XCTAssertEqual(rows[1].bagOrGate, "")
        XCTAssertNil(BangorBoard.rows(in: "<html>Access Denied</html>", writtenAt: Date()))
    }

    func testRemarks() {
        XCTAssertEqual(BangorBoard.remarks("Delayed Until 8:29 PM", isArrival: true), "8:29P")
        XCTAssertEqual(BangorBoard.remarks("Expected At 10:02 AM", isArrival: true), "10:02A")
        XCTAssertEqual(BangorBoard.remarks("Arrived At 9:02 AM", isArrival: true), "ARRIVED 9:02A")
        XCTAssertEqual(BangorBoard.remarks("Left Gate", isArrival: true), "LEFT GATE")
        XCTAssertEqual(BangorBoard.remarks("Left Gate", isArrival: false), "DEPARTED")
        XCTAssertEqual(BangorBoard.remarks("Delayed", isArrival: true), "DELAYED")
        XCTAssertEqual(BangorBoard.remarks("Canceled", isArrival: true), "CANCELLED")
        // The page writes the space before AM and PM as "&nbsp" without a semicolon.
        let html = page([("7:50 PM", "2052", "Delayed Until 8:29&nbspPM")])
        XCTAssertEqual(BangorBoard.rows(in: html, writtenAt: date("2027-01-01T20:00:00Z"))?.first?.remarks, "8:29P")
    }

    func testWorksOutTheDay() {
        // Morning: today, then tomorrow's first flights.
        XCTAssertEqual(
            days([("10:00 AM", "1", "On Time"), ("5:51 PM", "2", "On Time"), ("6:00 AM", "3", "On Time")], at: "2027-01-01T14:44:00Z"),
            [1, 1, 2]
        )
        // 11:40 PM: only tomorrow's are left.
        XCTAssertEqual(days([("6:00 AM", "1", "On Time"), ("7:10 AM", "2", "On Time")], at: "2027-01-02T04:40:00Z"), [2, 2])
        // 12:30 AM: last night's late flight is still on top.
        XCTAssertEqual(days([("11:25 PM", "1", "Delayed Until 1:05 AM"), ("6:00 AM", "2", "On Time")], at: "2027-01-02T05:30:00Z"), [1, 2])
        // Yesterday's leftovers come first.
        XCTAssertEqual(
            days([
                ("11:11 AM", "1", "In Flight"), ("3:02 PM", "2", "On Time"), ("9:33 AM", "3", "Arrived At 9:02 AM"),
                ("10:39 AM", "4", "Expected At 10:02 AM"), ("11:16 AM", "5", "In Flight"), ("8:16 AM", "6", "On Time")
            ], at: "2027-01-01T14:45:00Z"),
            [31, 31, 1, 1, 1, 2]
        )
    }

    func testKeepsTheNewsWhenAFlightIsListedTwice() {
        let html = page([("10:39 AM", "941", "On Time"), ("10:39 AM", "941", "Expected At 10:02 AM")])
        XCTAssertEqual(BangorBoard.rows(in: html, writtenAt: date("2027-01-01T14:45:00Z"))?.map(\.remarks), ["10:02A"])
    }

    func testLatePlaneIsStillComing() {
        let scheduled = date("2027-01-01T15:45:00Z")
        func coming(_ remarks: String, hoursLate: Double) -> Bool {
            BangorBoard.saysStillComing(remarks: remarks, scheduled: scheduled, now: scheduled.addingTimeInterval(hoursLate * 3600))
        }
        XCTAssertTrue(coming("IN FLIGHT", hoursLate: 0.5))
        XCTAssertTrue(coming("LEFT GATE", hoursLate: 1))
        XCTAssertFalse(coming("IN FLIGHT", hoursLate: 4))
        XCTAssertFalse(coming("ARRIVED 10:50A", hoursLate: 0.5))
    }

    func testStaleAfterTwoHours() throws {
        let written = try XCTUnwrap(BangorBoard.writtenAt(lastModified: "Fri, 01 Jan 2027 14:43:47 GMT"))
        XCTAssertEqual(written, date("2027-01-01T14:43:47Z"))
        XCTAssertFalse(BangorBoard.isStale(writtenAt: written, now: written.addingTimeInterval(20 * 60)))
        XCTAssertTrue(BangorBoard.isStale(writtenAt: written, now: written.addingTimeInterval(3 * 3600)))
        XCTAssertFalse(BangorBoard.isStale(writtenAt: nil, now: written))
    }
}
