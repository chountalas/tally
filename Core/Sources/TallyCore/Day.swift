import Foundation

/// A calendar day with no time or time zone. Billing is a matter of days, and
/// whole-number arithmetic keeps detection fast and free of DST surprises.
public struct Day: Hashable, Comparable, Sendable, Codable {
    /// Days since 1970-01-01.
    public let number: Int

    public init(number: Int) {
        self.number = number
    }

    public init(_ year: Int, _ month: Int, _ day: Int) {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        number = era * 146_097 + dayOfEra - 719_468
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    public static func today(calendar: Calendar = .current) -> Day {
        Day(.now, calendar: calendar)
    }

    public var components: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * mp + 2) / 5 + 1)
    }

    /// Noon on this day, so formatting never slips to a neighbouring date.
    public func date(calendar: Calendar = .current) -> Date {
        let parts = components
        return calendar.date(
            from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)
        ) ?? Date(timeIntervalSince1970: Double(number) * 86_400 + 43_200)
    }

    public func adding(days: Int) -> Day {
        Day(number: number + days)
    }

    /// Adds calendar months, landing on `anchor` (or the month's last day when
    /// the month is too short): Jan 31 → Feb 28 → Mar 31.
    public func adding(months: Int, anchor: Int? = nil) -> Day {
        let parts = components
        let total = parts.year * 12 + parts.month - 1 + months
        let year = total >= 0 ? total / 12 : (total - 11) / 12
        let month = total - year * 12 + 1
        return Day(year, month, min(anchor ?? parts.day, Day.length(ofMonth: month, year: year)))
    }

    public static func length(ofMonth month: Int, year: Int) -> Int {
        switch month {
        case 4, 6, 9, 11: 30
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        default: 31
        }
    }

    public static func < (lhs: Day, rhs: Day) -> Bool { lhs.number < rhs.number }
    public static func - (lhs: Day, rhs: Day) -> Int { lhs.number - rhs.number }
}
