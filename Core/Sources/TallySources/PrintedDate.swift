import Foundation
import TallyCore

/// A date the way people print it: "12/28", "Dec 28, 2025" or "28 December".
struct PrintedDate {
    let year: Int?
    let month: Int
    let number: Int

    /// Reads the date a text opens with.
    init?(leading text: Substring, isDayFirst: Bool) {
        let text = text.prefixMatch(of: Self.weekday).map { text[$0.range.upperBound...] } ?? text
        var found: (year: Int?, month: Int, number: Int)?
        if let match = text.prefixMatch(of: Self.yearFirst), let month = Int(match.2), let number = Int(match.3) {
            found = (Self.year(match.1), month, number)
        } else if let match = text.prefixMatch(of: Self.figures), let one = Int(match.1), let two = Int(match.2) {
            found = (Self.year(match.3), isDayFirst ? two : one, isDayFirst ? one : two)
        } else if let match = text.prefixMatch(of: Self.monthFirst), let month = Self.month(named: match.1), let number = Int(match.2) {
            found = (Self.year(match.3), month, number)
        } else if let match = text.prefixMatch(of: Self.dayFirst), let month = Self.month(named: match.2), let number = Int(match.1) {
            found = (Self.year(match.3 ?? match.4), month, number)
        }
        guard let found else { return nil }
        (year, month, number) = (found.year, found.month, found.number)
    }

    func day(in year: Int) -> Day? {
        guard (1990...2100).contains(year), (1...12).contains(month), number >= 1, number <= Day.length(ofMonth: month, year: year) else { return nil }
        return Day(year, month, number)
    }

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let yearFirst = /(\d{4})[-\/.](\d{2})[-\/.](\d{2})(?=\s|$)/
    nonisolated(unsafe) private static let figures = /(\d{1,2})[\/.-](\d{1,2})(?:[\/.-](\d{4}|\d{2}))?(?=[\s*]|$)/
    nonisolated(unsafe) private static let monthFirst = /([A-Za-z]{3,9})\.? ?(\d{1,2})(?:,? (\d{4}))?(?=[\s*]|$)/
    nonisolated(unsafe) private static let dayFirst = /(\d{1,2})[ -]?([A-Za-z]{3,9})\.?(?:,? (\d{4})|-(\d{4}|\d{2}))?(?=\s|$)/
    nonisolated(unsafe) private static let weekday = /(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]{0,6}\.?,? (?=[A-Z0-9])/

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    /// "Dec", "Sept" or "January", but not "Market".
    private static func month(named name: Substring) -> Int? {
        months.firstIndex { $0.hasPrefix(name.lowercased()) }.map { $0 + 1 }
    }

    private static func year(_ text: Substring?) -> Int? {
        text.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
    }
}
