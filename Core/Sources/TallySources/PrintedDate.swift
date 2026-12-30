import Foundation
import TallyCore

/// A date the way people print it: "12/28", "Dec 28, 2025" or "28 December".
struct PrintedDate {
    let year: Int?
    let month: Int
    let number: Int
    /// What comes after it.
    let rest: Substring
    /// The same with "2015" still in it, when that can also be where the name starts.
    let restWithYear: Substring?
    /// One statement writes them all the same way.
    let style: String

    /// Reads the date a text opens with.
    init?(leading text: Substring, isDayFirst: Bool) {
        let text = text.prefixMatch(of: Self.weekday).map { text[$0.range.upperBound...] } ?? text
        var found: (year: Int?, month: Int, number: Int, end: String.Index)?
        if let match = text.prefixMatch(of: Self.yearFirst), let month = Int(match.2), let number = Int(match.3) {
            found = (Self.year(match.1), month, number, match.range.upperBound)
        } else if let match = text.prefixMatch(of: Self.figures), let one = Int(match.1), let two = Int(match.2) {
            found = (Self.year(match.3), isDayFirst ? two : one, isDayFirst ? one : two, match.range.upperBound)
        } else if let match = text.prefixMatch(of: Self.monthFirst), let month = Self.month(named: match.1), let number = Int(match.2) {
            found = (Self.year(match.3), month, number, match.range.upperBound)
        } else if let match = text.prefixMatch(of: Self.dayFirst), let month = Self.month(named: match.2), let number = Int(match.1) {
            found = (Self.year(match.3 ?? match.4), month, number, match.range.upperBound)
        }
        guard let found else { return nil }
        (year, month, number) = (found.year, found.month, found.number)
        rest = text[found.end...].drop { $0.isWhitespace || $0 == "*" }
        let written = text[..<found.end]
        style = (written.contains(where: \.isLetter) ? "a" : "") + (found.year == nil ? "" : "y") + written.filter { "/.-".contains($0) }
        restWithYear = written.firstMatch(of: Self.looseYear).map { text[$0.1.startIndex...] }
    }

    func day(in year: Int) -> Day? { Self.day(year, month, number) }

    /// The first two numbers of every date in a line that is written in numbers with a year, or of the one it starts with.
    static func pairs(in line: Substring, atStart: Bool = false) -> [(Int, Int)] {
        guard line.contains(where: \.isNumber) else { return [] }
        if atStart { return line.prefixMatch(of: figures).flatMap { match in Int(match.1).flatMap { one in Int(match.2).map { [(one, $0)] } } } ?? [] }
        return line.matches(of: anyFigures).compactMap { match in Int(match.1).flatMap { one in Int(match.2).map { (one, $0) } } }
    }

    /// Every date in a line that says its year.
    static func days(in line: String, isDayFirst: Bool) -> [Day] {
        guard line.contains(where: \.isNumber) else { return [] }
        let figures = line.matches(of: anyFigures).compactMap { match -> Day? in
            guard let one = Int(match.1), let two = Int(match.2), let year = year(match.3) else { return nil }
            return day(year, isDayFirst ? two : one, isDayFirst ? one : two)
        }
        let monthFirst = line.matches(of: anyMonthFirst).compactMap { match in
            month(named: match.1).flatMap { day(Int(match.3) ?? 0, $0, Int(match.2) ?? 0) }
        }
        let dayFirst = line.matches(of: anyDayFirst).compactMap { match in
            month(named: match.2).flatMap { day(year(match.3 ?? match.4) ?? 0, $0, Int(match.1) ?? 0) }
        }
        let yearFirst = line.matches(of: anyYearFirst).compactMap { day(Int($0.1) ?? 0, Int($0.2) ?? 0, Int($0.3) ?? 0) }
        return figures + monthFirst + dayFirst + yearFirst
    }

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let yearFirst = /(\d{4})[-\/.](\d{2})[-\/.](\d{2})(?=\s|$)/
    nonisolated(unsafe) private static let figures = /(\d{1,2})[\/.-](\d{1,2})(?:[\/.-](\d{4}|\d{2}))?(?=[\s*]|$)/
    nonisolated(unsafe) private static let monthFirst = /([A-Za-z]{3,9})\.? ?(\d{1,2})(?:,? (\d{4}))?(?=[\s*]|$)/
    nonisolated(unsafe) private static let dayFirst = /(\d{1,2})[ -]?([A-Za-z]{3,9})\.?(?:,? (\d{4})|-(\d{4}|\d{2}))?(?=\s|$)/
    nonisolated(unsafe) private static let looseYear = /[A-Za-z\d]\.? (\d{4})$/
    nonisolated(unsafe) private static let weekday = /(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]{0,6}\.?,? (?=[A-Z0-9])/
    /// Swift's own idea of a word takes "28.12.2025" for one.
    nonisolated(unsafe) private static let anyFigures = /\b(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4}|\d{2})\b/.wordBoundaryKind(.simple)
    nonisolated(unsafe) private static let anyMonthFirst = /\b([A-Za-z]{3,9})\.? (\d{1,2}),? (\d{4})\b/
    nonisolated(unsafe) private static let anyDayFirst = /\b(\d{1,2})[ -]([A-Za-z]{3,9})\.?(?:,? (\d{4})|-(\d{4}|\d{2}))\b/
    nonisolated(unsafe) private static let anyYearFirst = /\b(\d{4})[-\/.](\d{2})[-\/.](\d{2})\b/.wordBoundaryKind(.simple)

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    /// "Dec", "Sept" or "January", but not "Market".
    private static func month(named name: Substring) -> Int? {
        months.firstIndex { $0.hasPrefix(name.lowercased()) }.map { $0 + 1 }
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Day? {
        guard (1990...2100).contains(year), (1...12).contains(month), day >= 1, day <= Day.length(ofMonth: month, year: year) else { return nil }
        return Day(year, month, day)
    }

    private static func year(_ text: Substring?) -> Int? {
        text.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
    }
}
