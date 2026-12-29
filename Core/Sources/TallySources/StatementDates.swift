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
    /// It says it was made at times too far apart for one statement.
    private(set) var isSpread = false

    nonisolated(unsafe) private static let own = /(?i)statement|closing|period|balance|activity|as of|through/
    nonisolated(unsafe) private static let made = /(?i)^(statement|closing|bill|billing)( closing| ending| end)? date\b/
    nonisolated(unsafe) private static let looksDated = /^\S{0,2}\d\S?[\/.-]\d/
    /// "lug 29", or "l9 Jul"
    nonisolated(unsafe) private static let looksWritten = /^(\S{3,4} \d{1,2}|\S{1,2} [A-Z][a-z]{2})\s/

    init(_ lines: [String], today: Day) {
        let opened = lines.filter { line in [false, true].contains { order in Self.leading(line[...], order).map { Figure.all(in: $0.rest).isEmpty == false } ?? false } }.map { $0[...] }
        let others = Set(lines).subtracting(opened.map(String.init))
        // The lines themselves say best whether the day comes first.
        let order = Self.isDayFirst(opened.flatMap { PrintedDate.pairs(in: Self.afterNumber($0) ?? $0, atStart: true) }) ?? Self.isDayFirst(others.flatMap { PrintedDate.pairs(in: $0[...]) })
        var tiers: [[Reading]] = [[], [], [], []]
        for isDayFirst in order.map({ [$0] }) ?? [false, true] {
            var weeks: [[ClosedRange<Day>]] = [[], [], [], []]
            var stated: [Day] = []
            for line in others {
                let days = PrintedDate.days(in: line, isDayFirst: isDayFirst).filter { $0 <= today }
                var isPeriod = false
                // An offer can last a year. A statement that does says what it is.
                if days.count == 2, let start = days.min(), let end = days.max(), (5...(line.contains(Self.own) ? 370 : 100)).contains(end - start) {
                    // What it says it covers. A purchase can be posted weeks later, as long as no day comes round twice.
                    let spare = max(0, 364 - (end - start)), after = min(7, spare)
                    weeks[0].append(start.adding(days: -min(45, spare - after))...end.adding(days: after))
                    isPeriod = true
                }
                let before = days.map { $0.adding(days: -100)...$0.adding(days: 7) }
                let isMade = line.contains(Self.made)
                if isMade { weeks[0] += before }
                if isMade || isPeriod { stated += days }
                if isPeriod || line.contains(Self.own) { weeks[1] += before }
                weeks[2] += before
            }
            // Or the lines have a year of their own.
            let days = opened.compactMap { line in Self.leading(line, isDayFirst).flatMap { date in date.year.flatMap(date.day) } }.filter { $0 <= today }
            if let start = days.min(), let end = days.max() { weeks[3] = [start...end] }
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
        // "28 Dec 25" on every line is a year. On one of them it may be 24 Hour Fitness.
        let years = dates.compactMap { date in Self.read(date, in: reading.weeks).map { $0.rest.hasPrefix("\($0.day.components.year % 100) ") } }
        hasShortYears = years.count >= 3 && years.allSatisfy { $0 }
    }

    /// Settled by a number above 12. `nil` when nothing settles it.
    private static func isDayFirst(_ pairs: [(Int, Int)]) -> Bool? {
        let first = pairs.count { $0.0 > 12 && $0.1 <= 12 }, second = pairs.count { $0.1 > 12 && $0.0 <= 12 }
        return first == second ? nil : first > second
    }

    /// The date a line opens with, and what follows it. `nil` when it's not a day this statement is about.
    func opening(_ text: Substring) -> (day: Day, rest: Substring)? {
        guard let reading, let found = Self.leading(text, reading.isDayFirst).flatMap({ Self.read($0, in: reading.weeks) }) else { return nil }
        return (found.day, hasShortYears ? found.rest.dropFirst(3) : found.rest)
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
