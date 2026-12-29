//
//  BoardFreshness.swift
//  Airwaytracker
//
//  The Bangor board page says when it was written ("as of Friday, December 25,
//  2026 at 11:09 PM"). It can stop updating for days while still loading fine,
//  so its rows are dated from that time, not from today.
//

import Foundation

enum BoardFreshness {
    /// The board is normally rewritten every few minutes.
    static let staleAfter: TimeInterval = 2 * 60 * 60

    /// When the board was written, in Bangor time; nil if the page doesn't say.
    static func updatedAt(_ html: String) -> Date? {
        let text = html.replacingOccurrences(of: "&nbsp;", with: " ")
        guard let range = text.range(
            of: #"[A-Za-z]+ \d{1,2}, \d{4} at \d{1,2}:\d{2}\s*[AP]M"#,
            options: [.regularExpression, .caseInsensitive]
        ) else { return nil }
        let stamp = text[range].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return formatter.date(from: stamp)
    }

    static func isStale(updatedAt: Date?, now: Date) -> Bool {
        guard let updatedAt else { return false }
        return now.timeIntervalSince(updatedAt) > staleAfter
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York")
        formatter.dateFormat = "MMMM d, yyyy 'at' h:mm a"
        return formatter
    }()
}
