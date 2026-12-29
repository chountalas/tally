import Foundation
import TallyCore

/// Turns the lines of a statement made for reading, such as a PDF, into the table
/// `StatementReader` knows how to read. A line counts when it opens with a date
/// and ends with an amount.
enum PrintedStatement {
    static func rows(in lines: [String], today: Day = .today()) -> [[String]] {
        let lines = lines.map { $0.replacing(/\s+/, with: " ").trimmingCharacters(in: ignored) }
        let isDayFirst = isDayFirst(lines)
        // Charges often leave out the year. The statement's own dates give it.
        let latest = lines.flatMap { dates(in: $0, isDayFirst: isDayFirst) }.filter { $0 <= today }.max() ?? today
        var entries: [Entry] = []
        var heading: Direction?
        var balance: Decimal?
        for line in lines {
            guard var entry = Entry(line, isDayFirst: isDayFirst, latest: latest) ?? Entry(line, after: entries.last, balance: balance) else {
                heading = Direction.named(by: line, current: heading)
                if line.localizedCaseInsensitiveContains("balance"), let amount = trailingAmounts(in: line[...]).amounts.last { balance = value(of: amount) }
                continue
            }
            entry.direction = heading
            if let next = entry.balance {
                // The balance going up or down says which way the money went.
                if let last = balance, abs(next - last) == abs(entry.amount) { entry.direction = next < last ? .out : .into }
                balance = next
            }
            entries.append(entry)
        }
        guard entries.isEmpty == false else { return [] }

        // A plus is the other side of a minus. Without one, it marks money that
        // came in, next to spending without a sign.
        if entries.contains(where: { $0.amount < 0 }) == false {
            for index in entries.indices where entries[index].hasPlus { entries[index].amount.negate() }
        }
        // Signs say it best. The reader works out which one means spending.
        let isSigned = entries.contains { $0.amount < 0 }
        let isDirected = isSigned == false && entries.contains { $0.direction != nil }
        return [["Date", "Description", "Currency"] + (isDirected ? ["Debit", "Credit"] : ["Amount"])] + entries.map { entry in
            let (year, month, day) = entry.day.components
            let amount = "\(entry.sign)\(entry.amount)"
            return [String(format: "%04d-%02d-%02d", year, month, day), entry.text, entry.currency] + (isDirected == false ? [amount] : entry.direction == .into ? ["", amount] : [amount, ""])
        }
    }

    /// Spaces, and the marks that point to a footnote.
    private static let ignored = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*†‡⧫♦◊◆"))

    // MARK: Headings

    private enum Direction {
        case out, into

        /// "Deposits and additions", "Purchases": which way the money under it went.
        static func named(by line: String, current: Direction?) -> Direction? {
            let text = line.lowercased()
            // Longer ones are small print. A total comes at the end of the lines it adds up.
            guard text.count <= 60, text.hasPrefix("total") == false else { return current }
            // The top of a table with money going both ways.
            if text.contains("date"), text.contains("balance") { return nil }
            let isInto = ["deposit", "additions", "credits", "payments received", "money in", "paid in"].contains(where: text.contains)
            let isOut = ["withdrawal", "purchase", "subtractions", "debits", "money out", "paid out", "new charges", "fees", "cash advances", "checks paid"].contains(where: text.contains)
            if isInto, isOut { return nil }
            return isInto ? .into : isOut ? .out : current
        }
    }

    // MARK: Lines

    private struct Entry {
        let day: Day
        let text: String
        var amount: Decimal
        let hasPlus: Bool
        /// What was left in the account after it.
        let balance: Decimal?
        /// "€", when the statement prints one.
        let sign: String
        /// "CAD", when the statement prints it by the amount.
        let currency: String
        var direction: Direction?

        init?(_ line: String, isDayFirst: Bool, latest: Day) {
            guard let (day, rest) = PrintedStatement.leadingDay(in: line[...], isDayFirst: isDayFirst, latest: latest),
                  // "Dec 16 - Jan 15" is what the statement covers.
                  rest.prefixMatch(of: /([-–—]|to\b|through\b)/) == nil else { return nil }
            // The day it was posted often comes second.
            self.init(day: day, words: PrintedStatement.leadingDay(in: rest, isDayFirst: isDayFirst, latest: latest)?.rest ?? rest)
        }

        /// Some banks print the date only once for everything on one day. The balance
        /// after it has to move by the amount, or the line is a total.
        init?(_ line: String, after last: Entry?, balance before: Decimal?) {
            guard let last, last.balance != nil, let before else { return nil }
            self.init(day: last.day, words: line[...])
            guard let balance, abs(balance - before) == abs(amount) else { return nil }
        }

        private init?(day: Day, words: Substring) {
            let (text, amounts) = PrintedStatement.trailingAmounts(in: words)
            let name = text.trimmingCharacters(in: .whitespaces)
            guard name.count(where: \.isLetter) >= 2, name.localizedCaseInsensitiveContains("balance") == false else { return nil }
            // Apple Card puts "3% $0.33", the cash back, before the amount.
            let hasCashBack = amounts.count == 2 && name.hasSuffix("%")
            guard let written = hasCashBack ? amounts.last : amounts.first, let amount = PrintedStatement.value(of: written) else { return nil }
            self.day = day
            self.text = hasCashBack ? name.replacing(/\s*\d+%$/, with: "") : name
            self.amount = amount
            hasPlus = written.contains("+")
            balance = amounts.count > 1 && hasCashBack == false ? amounts.last.flatMap(PrintedStatement.value) : nil
            sign = written.first { "€£".contains($0) }.map(String.init) ?? ""
            currency = ["USD", "CAD"].first(where: written.contains) ?? ""
        }
    }

    /// The amounts a line ends with, and what comes before them.
    private static func trailingAmounts(in line: Substring) -> (text: Substring, amounts: [Substring]) {
        var text = line
        var amounts: [Substring] = []
        while let match = text.firstMatch(of: /(?:^|\s)([-−+(]?\s?(?:[$€£]|USD|CAD)?\s?[-−]?\d{1,3}(?:[.,]?\d{3})*[.,]\d{2}\)?[-−]?(?:\s?(?:CR|DR))?)\s*$/) {
            amounts.insert(match.1, at: 0)
            text = text[..<match.range.lowerBound]
        }
        return (text, amounts)
    }

    /// Always has cents, so the digits alone will do.
    private static func value(of text: Substring) -> Decimal? {
        guard let cents = Decimal(string: String(text.filter(\.isNumber))) else { return nil }
        return (text.contains { "-−(".contains($0) } || text.hasSuffix("CR") ? -cents : cents) / 100
    }

    // MARK: Dates

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    /// "Dec", "Sept" or "January", but not "Market".
    private static func month(named name: Substring) -> Int? {
        months.firstIndex { $0.hasPrefix(name.lowercased()) }.map { $0 + 1 }
    }

    /// Settled by days above 12, or else by how the person's own country writes it.
    private static func isDayFirst(_ lines: [String]) -> Bool {
        let pairs = lines.compactMap { line -> (Int, Int)? in
            guard let match = line.prefixMatch(of: /(\d{1,2})[\/.-](\d{1,2})\b/), let one = Int(match.1), let two = Int(match.2), max(one, two) <= 31, min(one, two) <= 12 else { return nil }
            return trailingAmounts(in: line[...]).amounts.isEmpty ? nil : (one, two)
        }
        let first = pairs.count { $0.0 > 12 }, second = pairs.count { $0.1 > 12 }
        return first == second ? DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current)?.first == "d" : first > second
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Day? {
        guard (1990...2100).contains(year), (1...12).contains(month), day >= 1, day <= Day.length(ofMonth: month, year: year) else { return nil }
        return Day(year, month, day)
    }

    private static func year(_ text: Substring?) -> Int? {
        text.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
    }

    /// Every date in a line that says its year.
    private static func dates(in line: String, isDayFirst: Bool) -> [Day] {
        let figures = line.matches(of: /\b(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4}|\d{2})\b/).compactMap { match -> Day? in
            guard let one = Int(match.1), let two = Int(match.2), let year = year(match.3) else { return nil }
            return day(year, isDayFirst ? two : one, isDayFirst ? one : two)
        }
        let monthFirst = line.matches(of: /\b([A-Za-z]{3,9})\.? (\d{1,2}),? (\d{4})\b/).compactMap { match in
            month(named: match.1).flatMap { day(Int(match.3) ?? 0, $0, Int(match.2) ?? 0) }
        }
        let dayFirst = line.matches(of: /\b(\d{1,2}) ([A-Za-z]{3,9})\.?,? (\d{4})\b/).compactMap { match in
            month(named: match.2).flatMap { day(Int(match.3) ?? 0, $0, Int(match.1) ?? 0) }
        }
        return figures + monthFirst + dayFirst
    }

    /// The date a line opens with, and what follows it.
    private static func leadingDay(in text: Substring, isDayFirst: Bool, latest: Day) -> (day: Day, rest: Substring)? {
        var found: (year: Int?, month: Int, day: Int, end: String.Index)?
        if let match = text.prefixMatch(of: /(\d{4})-(\d{2})-(\d{2})(?=\s|$)/), let month = Int(match.2), let number = Int(match.3) {
            found = (year(match.1), month, number, match.range.upperBound)
        } else if let match = text.prefixMatch(of: /(\d{1,2})[\/.-](\d{1,2})(?:[\/.-](\d{4}|\d{2}))?(?=[\s*]|$)/), let one = Int(match.1), let two = Int(match.2) {
            found = (year(match.3), isDayFirst ? two : one, isDayFirst ? one : two, match.range.upperBound)
        } else if let match = text.prefixMatch(of: /([A-Za-z]{3,9})\.? ?(\d{1,2})(?:,? (\d{4}))?(?=[\s*]|$)/), let month = month(named: match.1), let number = Int(match.2) {
            found = (year(match.3), month, number, match.range.upperBound)
        } else if let match = text.prefixMatch(of: /(\d{1,2}) ?([A-Za-z]{3,9})\.?(?:,? (\d{4}))?(?=\s|$)/), let month = month(named: match.2), let number = Int(match.1) {
            found = (year(match.3), month, number, match.range.upperBound)
        }
        guard let found else { return nil }
        let rest = text[found.end...].drop { $0.isWhitespace || $0 == "*" }
        if let year = found.year { return day(year, found.month, found.day).map { ($0, rest) } }
        // The last time that day came round before the statement was made. One posted a few days after still counts.
        let newest = latest.adding(days: 7)
        return [1, 0, -1, -2].lazy.compactMap { day(latest.components.year + $0, found.month, found.day) }.first { $0 <= newest }.map { ($0, rest) }
    }
}
