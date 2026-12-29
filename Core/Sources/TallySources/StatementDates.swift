import Foundation
import TallyCore

/// Reads the dates on the lines of one statement. They often leave out the year, and 01/02
/// can be two days. So they have to fall in the weeks before the statement was made, and
/// one that can still be two days isn't read.
struct StatementDates {
    /// The orders and weeks to go by. More than one when the file holds more than one statement.
    private struct Reading {
        let isDayFirst: Bool
        var weeks: [ClosedRange<Day>]
        /// When it says it was made, or what it covers.
        let stated: [Day]
    }

    private var reading: Reading?
    private var hasShortYears = false
    private var usual: String?
    /// Ways of writing a date that only a line or two have, such as "7-11 STORE".
    private var rare: Set<String> = []
    /// It says it was made at times too far apart for one statement.
    private(set) var isSpread = false

    nonisolated(unsafe) private static let own = /(?i)statement|closing|period|balance|activity|as of|through/
    nonisolated(unsafe) private static let made = /(?i)^(statement|closing|bill|billing)( closing| ending| end)? date\b/
    nonisolated(unsafe) private static let looksDated = /^\S{0,2}\d\S?[\/.-]\d/
    /// "lug 29", or "l9 Jul"
    nonisolated(unsafe) private static let looksWritten = /^(\S{3,4} \d{1,2}|\S{1,2} [A-Z][a-z]{2})\s/

    init(_ lines: [String], today: Day) {
        let opened = lines.filter { line in Figure.isAll(of: line[...]) == false && [false, true].contains { order in Self.leading(line[...], order).map { Figure.all(in: $0.rest).isEmpty == false } ?? false } }.map { $0[...] }
        let others = Set(lines).subtracting(opened.map(String.init))
        // The lines themselves say best whether the day comes first.
        let order = Self.isDayFirst(opened.flatMap { PrintedDate.pairs(in: Self.afterNumber($0) ?? $0, atStart: true) }) ?? Self.isDayFirst(others.flatMap { PrintedDate.pairs(in: $0[...]) })
        var tiers: [[Reading]] = [[], [], [], [], []]
        for isDayFirst in order.map({ [$0] }) ?? [false, true] {
            var weeks: [[ClosedRange<Day>]] = [[], [], [], [], []]
            var stated: [Day] = []
            for line in others {
                let days = PrintedDate.days(in: line, isDayFirst: isDayFirst).filter { $0 <= today }
                var isPeriod = false, isLong = false
                // An offer can last a year. A statement that does says what it is.
                if days.count == 2, let start = days.min(), let end = days.max(), (5...(line.contains(Self.own) ? 370 : 100)).contains(end - start) {
                    // What it says it covers. A purchase can be posted weeks later, as long as no day comes round twice.
                    let spare = max(0, 364 - (end - start)), after = min(7, spare)
                    isLong = end - start > 100
                    weeks[isLong ? 2 : 0].append(start.adding(days: -min(45, spare - after))...end.adding(days: after))
                    isPeriod = true
                }
                let before = days.map { $0.adding(days: -100)...$0.adding(days: 7) }
                let isMade = line.contains(Self.made)
                if isMade { weeks[0] += before }
                if isMade || isPeriod { stated += days }
                if isLong { continue }
                if isPeriod || line.contains(Self.own) { weeks[1] += before }
                weeks[3] += before
            }
            // Or the lines have a year of their own.
            let days = opened.compactMap { line in Self.leading(line, isDayFirst).flatMap { date in date.year.flatMap(date.day) } }.filter { $0 <= today }
            if let start = days.min(), let end = days.max() { weeks[4] = [start...end] }
            for tier in tiers.indices { tiers[tier].append(Reading(isDayFirst: isDayFirst, weeks: Array(Set(weeks[tier]).prefix(40)), stated: stated)) }
        }
        // What it says about itself goes first, as long as that fits the lines.
        for tier in tiers {
            let tried = tier.map { reading in (reading: reading, days: opened.map { Self.leading($0, reading.isDayFirst).flatMap { Self.read($0, in: reading.weeks)?.day } }) }
            guard let best = tried.max(by: { $0.days.count { $0 != nil } < $1.days.count { $0 != nil } }), best.days.count(where: { $0 != nil }) * 5 >= opened.count * 4 else { continue }
            guard tried.allSatisfy({ $0.days == best.days || $0.days.count { $0 != nil } < best.days.count { $0 != nil } }) else { return }
            reading = best.reading
            break
        }
        guard let reading else { return }
        if let start = reading.stated.min(), let end = reading.stated.max() { isSpread = end - start > 100 }
        let dates = opened.compactMap { Self.leading($0, reading.isDayFirst) }
        usual = Dictionary(dates.map { ($0.style, 1) }, uniquingKeysWith: +).first { $0.value * 2 > dates.count }?.key
        let styles = Dictionary(dates.map { (Self.plain($0.style), 1) }, uniquingKeysWith: +)
        if let main = styles.first(where: { $0.value * 2 > dates.count })?.key { rare = Set(styles.filter { $0.key != main && ($0.value == 1 || $0.value * 5 <= dates.count) }.keys) }
        // "28 Dec 25" on every line is a year. On one of them it may be 24 Hour Fitness.
        let years = lines.compactMap { line in Self.leading(line[...], reading.isDayFirst).flatMap { $0.year == nil ? Self.read($0, in: reading.weeks) : nil }.map { Self.shortYear($0) != nil } }
        hasShortYears = years.count { $0 } >= 3 && years.count { $0 } * 5 >= years.count * 4
    }

    /// Settled by a number above 12. `nil` when nothing settles it.
    private static func isDayFirst(_ pairs: [(Int, Int)]) -> Bool? {
        let first = pairs.count { $0.0 > 12 && $0.1 <= 12 }, second = pairs.count { $0.1 > 12 && $0.0 <= 12 }
        return first == second ? nil : first > second
    }

    /// The same with and without a year.
    private static func plain(_ style: String) -> String { style.filter { $0 != "y" } }

    /// The date a line opens with, and what follows it. `nil` when it's not a day this statement is about.
    func opening(_ text: Substring) -> (day: Day, rest: Substring)? {
        guard let reading, let date = Self.leading(text, reading.isDayFirst), rare.contains(Self.plain(date.style)) == false,
              let found = Self.read(date, in: reading.weeks), Figure.isAll(of: text) == false else { return nil }
        return (found.day, hasShortYears ? Self.shortYear(found) ?? found.rest : found.rest)
    }

    /// What follows the "25" of "28 Dec 25".
    private static func shortYear(_ found: (day: Day, rest: Substring)) -> Substring? {
        found.rest.hasPrefix("\(found.day.components.year % 100) ") ? found.rest.dropFirst(3) : nil
    }

    private static func leading(_ text: Substring, _ isDayFirst: Bool) -> PrintedDate? {
        PrintedDate(leading: text, isDayFirst: isDayFirst) ?? afterNumber(text).flatMap { PrintedDate(leading: $0, isDayFirst: isDayFirst) }
    }

    /// Some lines start with the number of the card or the check.
    private static func afterNumber(_ text: Substring) -> Substring? {
        let number = text.prefix { $0.isNumber }
        let rest = text[number.endIndex...].drop { $0 == "*" }
        return (2...6).contains(number.count) && rest.first == " " ? rest.dropFirst() : nil
    }

    /// Not the date at the top of a page, which is written another way.
    func isUsual(_ text: String) -> Bool {
        usual == nil || reading.flatMap { PrintedDate(leading: text[...], isDayFirst: $0.isDayFirst) }?.style == usual
    }

    /// Opens with a date that can't be read, so it isn't from the same day as the line above.
    func looksDated(_ text: String) -> Bool {
        text.contains(Self.looksDated) || usual?.hasPrefix("a") == true && text.contains(Self.looksWritten) || PrintedDate(leading: text[...], isDayFirst: reading?.isDayFirst ?? false) != nil
    }

    /// The one day it can be. "Dec 28 2015 Main St" isn't from 2015 when nothing else is.
    private static func read(_ date: PrintedDate, in weeks: [ClosedRange<Day>]) -> (day: Day, rest: Substring)? {
        if let year = date.year, let day = date.day(in: year), weeks.contains(where: { $0.contains(day) }) { return (day, date.rest) }
        guard let rest = date.year == nil ? date.rest : date.restWithYear else { return nil }
        let days = Set(weeks.flatMap { weeks in
            let last = weeks.upperBound.components.year
            return [last, last - 1].compactMap { date.day(in: $0) }.filter(weeks.contains)
        })
        return days.count == 1 ? days.first.map { ($0, rest) } : nil
    }
}
