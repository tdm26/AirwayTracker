//
//  BangorBoard.swift
//  Airwaytracker
//
//  Reads the flight board on Bangor airport's website: one AeroCloud page for
//  arrivals and one for departures. The older page the app used to read stopped
//  updating on December 25, 2026.
//

import Foundation

enum BangorBoard {
    struct Row: Equatable {
        /// "AA", "DL", "UA"…
        let airlineCode: String
        /// "PHL"
        let airportCode: String
        let city: String
        let flightNumber: String
        /// "10:45A"
        let time: String
        /// "ON TIME", a new time like "8:29P", "IN FLIGHT", "ARRIVED 9:02A"…
        let remarks: String
        /// Bag belt for arrivals, gate for departures; empty until it's assigned.
        let bagOrGate: String
        /// Start of the Bangor day the flight belongs to.
        var day: Date
    }

    static func url(arrivals: Bool) -> URL {
        URL(string: "https://aerocloud-us-fids-widgets.s3.us-east-2.amazonaws.com/bgr_\(arrivals ? "arr" : "dep").html")!
    }

    // MARK: - Freshness

    /// The pages are normally rewritten every minute or so.
    static let staleAfter: TimeInterval = 2 * 60 * 60

    /// When a page was written, from its "Last-Modified" header.
    static func writtenAt(lastModified: String?) -> Date? {
        lastModified.flatMap(httpDateFormatter.date)
    }

    static func isStale(writtenAt: Date?, now: Date) -> Bool {
        guard let writtenAt else { return false }
        return now.timeIntervalSince(writtenAt) > staleAfter
    }

    // MARK: - Reading

    /// The page's flights, or nil if it isn't a flight board.
    static func rows(in html: String, writtenAt: Date) -> [Row]? {
        let isArrivals = html.contains(#"id="arrTable""#)
        guard isArrivals || html.contains(#"id="depTable""#) else { return nil }

        let undated = matches(rowPattern, in: html).compactMap { groups -> Row? in
            let cells = matches(cellPattern, in: groups[1])
            guard cells.count >= 6 else { return nil }
            let time = boardTime(text(cells[1][2]))
            let number = text(cells[3][2])
            guard minutes(time) != nil, !number.isEmpty else { return nil }
            let place = text(cells[4][2])
            return Row(
                airlineCode: cells[2][1],
                airportCode: cells[0][1],
                city: text(cells[0][2]),
                flightNumber: number,
                time: time,
                remarks: remarks(text(cells[5][2]), isArrival: isArrivals),
                bagOrGate: place == "TBA" ? "" : place,
                day: .distantPast
            )
        }
        return withoutRepeats(dated(undated, writtenAt: writtenAt))
    }

    /// "Delayed Until 8:29 PM" and "Expected At 10:02 AM" become the new time
    /// alone, which is how the rest of the app spots a changed time.
    static func remarks(_ text: String, isArrival: Bool) -> String {
        let upper = text.uppercased()
        let time = matches(timePattern, in: upper).first.map { boardTime($0[0]) }
        if upper.contains("CANCEL") { return "CANCELLED" }
        if upper.hasPrefix("ARRIVED") || upper.hasPrefix("LANDED") || upper.hasPrefix("DEPARTED") {
            let word = upper.prefix { $0.isLetter }
            return time.map { "\(word) \($0)" } ?? String(word)
        }
        // Off a Bangor gate means it left; off another airport's means it's coming.
        if !isArrival, upper == "LEFT GATE" || upper == "IN FLIGHT" { return "DEPARTED" }
        return time ?? upper
    }

    /// True for a late plane the board still has on its way, for a few hours at
    /// most in case the board missed its landing.
    static func saysStillComing(remarks: String, scheduled: Date?, now: Date) -> Bool {
        guard let scheduled, ["IN FLIGHT", "LEFT GATE"].contains(remarks) else { return false }
        return now.timeIntervalSince(scheduled) < 3 * 60 * 60
    }

    // MARK: - Days

    /// The page gives times but no dates. It lists a day in time order, then the
    /// next one, and can start with yesterday's leftovers, so this picks the
    /// starting day that fits the times and remarks best.
    private static func dated(_ rows: [Row], writtenAt: Date) -> [Row] {
        let today = calendar.startOfDay(for: writtenAt)
        var dayIndexes: [Int] = []
        var previous = 0
        for row in rows {
            let time = minutes(row.time) ?? 0
            dayIndexes.append((dayIndexes.last ?? 0) + (time < previous ? 1 : 0))
            previous = time
        }

        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }

        func misfit(startingAt start: Int) -> Int {
            var misfits = 0
            var hasFlightSoon = false
            for (row, index) in zip(rows, dayIndexes) {
                let scheduled = calendar.date(byAdding: .minute, value: minutes(row.time) ?? 0, to: day(start + index)) ?? writtenAt
                let hours = scheduled.timeIntervalSince(writtenAt) / 3600
                if row.remarks == "ON TIME" { misfits += hours < -3 ? 1 : 0 } else { misfits += hours > 12 ? 1 : 0 }
                if hours > -3, hours < 12 { hasFlightSoon = true }
            }
            return misfits + (hasFlightSoon ? 0 : 1)
        }

        let start = [0, -1, 1].min { misfit(startingAt: $0) < misfit(startingAt: $1) } ?? 0
        return zip(rows, dayIndexes).map { row, index in
            var row = row
            row.day = day(start + index)
            return row
        }
    }

    /// The page can list one flight twice, once without its latest news.
    private static func withoutRepeats(_ rows: [Row]) -> [Row] {
        var result: [Row] = []
        for row in rows {
            if let index = result.firstIndex(where: {
                $0.airlineCode == row.airlineCode && $0.flightNumber == row.flightNumber
                    && $0.time == row.time && $0.day == row.day
            }) {
                if result[index].remarks == "ON TIME" { result[index] = row }
            } else {
                result.append(row)
            }
        }
        return result
    }

    // MARK: - Text

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }()

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    private static let rowPattern = try! NSRegularExpression(
        pattern: #"<tr class="row[^>]*>(.*?)</tr>"#, options: .dotMatchesLineSeparators
    )
    /// Each cell's id (airport or airline code, if it has one) and contents.
    private static let cellPattern = try! NSRegularExpression(
        pattern: #"<td(?: id="([^"]*)")?[^>]*>(.*?)</td>"#, options: .dotMatchesLineSeparators
    )
    private static let timePattern = try! NSRegularExpression(pattern: #"\d{1,2}:\d{2}\s*[AP]M"#)

    /// Every match, each as its groups ("" for a group that's missing).
    private static func matches(_ pattern: NSRegularExpression, in text: String) -> [[String]] {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
        }
    }

    private static func text(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            // The page writes it without the semicolon.
            .replacingOccurrences(of: "&nbsp;?", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "10:45 AM" → "10:45A".
    private static func boardTime(_ text: String) -> String {
        String(text.uppercased().filter { !$0.isWhitespace && $0 != "M" })
    }

    /// "10:45A" → 645; nil if it isn't a time.
    private static func minutes(_ time: String) -> Int? {
        let parts = time.dropLast().split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, let half = time.last, half == "A" || half == "P" else { return nil }
        return parts[0] % 12 * 60 + parts[1] + (half == "P" ? 720 : 0)
    }
}
