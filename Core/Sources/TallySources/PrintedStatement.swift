import Foundation
import TallyCore

/// Turns the lines of a statement made for reading, such as a PDF, into the table
/// `StatementReader` knows how to read. A line counts when it opens with a date, ends
/// with an amount, and the statement itself says which way the money went: a balance
/// that moved by it, a sign, or the heading above it. A line that nothing settles is
/// only counted, so the person hears that something may be missing.
struct PrintedStatement {
    private(set) var rows = [["Date", "Description", "Currency", "Debit", "Credit"]]
    private(set) var unreadable = 0
    /// Lines that say money went out.
    private(set) var charges = 0

    /// Longer ones aren't rows, and searching them takes too long.
    private static let longestLine = 300

    init(lines: [String], today: Day = .today()) {
        let lines = lines.filter { $0.utf8.count <= Self.longestLine * 4 }.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: Self.ignored) }
            .filter { $0.isEmpty == false && $0.count <= Self.longestLine }
        var page = Page(lines, today: today)
        page.followBalances()
        let evidence = Evidence(page)
        for row in page.rows where row.isLeftOut == false {
            guard let amount = row.amount, let direction = row.proven ?? evidence.direction(of: row, amount) else {
                // A line without a date may be anything.
                if row.isDated { unreadable += 1 }
                continue
            }
            guard amount.cents > 0 else { continue }
            let (year, month, day) = row.day.components
            let money = "\(amount.sign)\(amount.cents / 100).\(String(format: "%02d", amount.cents % 100))"
            if direction == .out { charges += 1 }
            rows.append([String(format: "%04d-%02d-%02d", year, month, day), row.text, amount.currency] + (direction == .out ? [money, ""] : ["", money]))
        }
    }

    /// Spaces, and the marks that point to a footnote.
    private static let ignored = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*†‡⧫♦◊◆"))
}

private enum Direction { case out, into }

// MARK: Amounts

private struct Figure {
    enum Mark { case none, minus, plus, credit, debit }

    let cents: Int
    let mark: Mark
    /// "€", when the statement prints one.
    let sign: String
    /// "CAD", when the statement prints it by the amount.
    let currency: String
    /// "1 234,56" can be one amount, or an amount after a name that ends in 1.
    let isUnclear: Bool

    var balance: Int { mark == .minus || mark == .debit ? -cents : cents }

    private static let codes = ["USD", "CAD", "EUR", "GBP", "AUD", "NZD", "CHF"]

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let ending = /(?:^|\s)([-−+(]?\s?(?:[$€£]|USD|CAD|EUR|GBP|AUD|NZD|CHF)?\s?[-−]?(\d{1,3}(?:[.,]?\d{3})*)([.,])\d{2}\)?[-−]?(?:\s?(?:CR|DR))?)\s*$/

    /// The amounts a line ends with, and what comes before them.
    static func trailing(in line: Substring) -> (text: Substring, figures: [Figure]) {
        var text = line
        var figures: [Figure] = []
        while figures.count < 4, let match = text.firstMatch(of: ending) {
            let written = match.1
            let digits = written.filter(\.isNumber)
            guard digits.count <= 11, let cents = Int(digits) else { break }
            text = text[..<match.range.lowerBound]
            let mark: Mark = written.hasSuffix("CR") ? .credit : written.hasSuffix("DR") ? .debit : written.contains("+") ? .plus : written.contains { "-−(".contains($0) } ? .minus : .none
            figures.insert(Figure(
                cents: cents, mark: mark, sign: written.first { "€£".contains($0) }.map(String.init) ?? "", currency: codes.first(where: written.contains) ?? "",
                isUnclear: match.3 == "," && match.2.count == 3 && written.first?.isNumber == true && text.last?.isNumber == true
            ), at: 0)
        }
        return (text, figures)
    }
}

// MARK: Lines

private struct Row {
    let day: Day
    /// Some banks print the date only once for everything on one day.
    let isDated: Bool
    let text: String
    var figures: [Figure]
    let heading: Page.Heading
    /// What the balances say about it.
    var proven: Direction?
    /// The balances don't fit it, so something was misread.
    var isWrong = false
    /// The balances fit without it, or there are none to vouch for a line without a date.
    var isLeftOut = false

    /// The balance comes last.
    var amount: Figure? { isWrong || figures.count > 1 && proven == nil && hasBalance == false ? nil : figures.dropLast(hasBalance ? 1 : 0).last }
    var hasBalance = false
}

private struct Page {
    enum Heading { case none, unclear, out, into }

    var rows: [Row] = []
    /// Printed by themselves, such as the one the statement starts with.
    var balances: Set<Int> = []
    /// Cards have to print both of these.
    let isCard: Bool

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let total = /(?i)^(sub)?totals?($|:| (new|fees|interest|deposits|withdrawals|purchases|charges|payments|credits|debits|money|amount|for|of|due|paid|spent)\b)|\b(payment|amount) due\b|\bminimum payment\b/
    nonisolated(unsafe) private static let range = /([-–—]|to\b|through\b)/
    nonisolated(unsafe) private static let balance = /(?i)balance|(brought|carried) forward/
    nonisolated(unsafe) private static let amount = /[$€£]?[\d,]+\.\d{2}\s/
    nonisolated(unsafe) private static let share = /\s*(\d{1,2})%$/
    nonisolated(unsafe) private static let numbers = /(\d{1,2})[\/.-](\d{1,2})(?!\d)/

    init(_ lines: [String], today: Day) {
        let isDayFirst = Self.isDayFirst(lines)
        // Charges often leave out the year. The statement's own dates give it.
        let latest = lines.filter { $0.localizedCaseInsensitiveContains("sort code") == false }.flatMap { PrintedDate.days(in: $0, isDayFirst: isDayFirst) }.filter { $0 <= today }.max() ?? today
        let all = lines.joined(separator: "\n").lowercased()
        isCard = all.contains("minimum payment") && all.contains(/credit limit|credit line|available credit/)
        var heading = Heading.none
        for line in lines {
            let opening = Self.leadingDay(in: line[...], isDayFirst: isDayFirst, latest: latest)
            // "Dec 16 - Jan 15" is what the statement covers.
            if let opening, opening.rest.prefixMatch(of: Self.range) != nil { continue }
            // The day it was posted often comes second.
            let words = opening.map { Self.leadingDay(in: $0.rest, isDayFirst: isDayFirst, latest: latest)?.rest ?? $0.rest } ?? line[...]
            var (text, figures) = Figure.trailing(in: words)
            var name = text.trimmingCharacters(in: .whitespaces)
            if name.contains(Self.balance) {
                balances.formUnion(figures.map(\.balance))
                figures = []
            }
            guard figures.isEmpty == false else {
                heading = Self.heading(line) ?? heading
                continue
            }
            // A total comes at the end of the lines it adds up.
            if name.contains(Self.total) {
                if opening == nil { heading = .none }
                continue
            }
            guard let day = opening?.day ?? rows.last?.day, name.count(where: \.isLetter) >= 2,
                  // A table of what was left on each day has amounts in the middle too.
                  name.prefixMatch(of: Self.amount) == nil else { continue }
            // Apple Card puts "3% $0.33", the cash back, before the amount.
            if figures.count == 2, let share = name.firstMatch(of: Self.share), let percent = Int(share.1), abs(figures[0].cents * 100 - percent * figures[1].cents) <= 100 {
                name = String(name[..<share.range.lowerBound])
                figures.removeFirst()
            }
            rows.append(Row(day: day, isDated: opening != nil, text: name, figures: figures, heading: heading))
        }
    }

    // MARK: Headings

    private static let intoWords: Set<String> = ["deposit", "deposits", "additions", "credits"]
    private static let outWords: Set<String> = ["withdrawal", "withdrawals", "purchase", "purchases", "subtractions", "debits", "charges", "fees", "advances", "checks", "charged"]
    private static let otherWords: Set<String> = [
        "payment", "payments", "received", "money", "in", "out", "paid", "and", "other", "your", "account", "card", "electronic", "atm", "debit", "new", "cash", "interest", "standard",
        "transactions", "transaction", "activity", "detail", "details", "date", "of", "description", "amount", "balance", "posted", "posting", "continued", "adjustments", "service", "this", "period", "the"
    ]

    /// "Deposits and additions", "Purchases": which way the money under it went. A line
    /// with any other word in it, such as "Security deposit", isn't a heading.
    private static func heading(_ line: String) -> Heading? {
        guard line.contains(where: \.isNumber) == false else { return nil }
        let words = line.lowercased().split { $0.isLetter == false }.map(String.init)
        guard words.isEmpty == false, words.allSatisfy({ intoWords.contains($0) || outWords.contains($0) || otherWords.contains($0) }) else { return nil }
        let text = words.joined(separator: " ")
        let isInto = words.contains(where: intoWords.contains) || text.contains(/\b(payments received|money in|paid in)\b/)
        let isOut = words.contains(where: outWords.contains) || text.contains(/\b(money out|paid out)\b|\bmoney in out\b/)
        if isInto != isOut { return isInto ? .into : .out }
        // The top of a table with money going both ways, or payments made or received.
        if isInto || words.contains("payments") || words.contains("balance") { return .unclear }
        return words.contains { ["transactions", "activity"].contains($0) } ? Heading.none : nil
    }

    // MARK: Dates

    /// Settled by days above 12, then by which order keeps the lines close together,
    /// or else by how the person's own country writes it.
    private static func isDayFirst(_ lines: [String]) -> Bool {
        let pairs = lines.compactMap { line -> (Int, Int)? in
            guard let match = line.prefixMatch(of: numbers), let one = Int(match.1), let two = Int(match.2), max(one, two) <= 31, (1...12).contains(min(one, two)) else { return nil }
            return Figure.trailing(in: line[match.range.upperBound...]).figures.isEmpty ? nil : (one, two)
        }
        let first = pairs.count { $0.0 > 12 }, second = pairs.count { $0.1 > 12 }
        if first != second { return first > second }
        let days = zip(pairs, pairs.dropFirst()).reduce(0) { $0 + abs(($1.0.1 - $1.1.1) * 31 + $1.0.0 - $1.1.0) }
        let months = zip(pairs, pairs.dropFirst()).reduce(0) { $0 + abs(($1.0.0 - $1.1.0) * 31 + $1.0.1 - $1.1.1) }
        return days == months ? PrintedDate.isDayFirstHere : days < months
    }

    /// The date a line opens with, and what follows it.
    private static func leadingDay(in text: Substring, isDayFirst: Bool, latest: Day) -> (day: Day, rest: Substring)? {
        guard let date = PrintedDate(leading: text, isDayFirst: isDayFirst) else { return nil }
        if let year = date.year { return date.day(in: year).map { ($0, date.rest) } }
        // The last time that day came round before the statement was made. One posted a few days after still counts.
        let newest = latest.adding(days: 7)
        return [1, 0, -1, -2].lazy.compactMap { date.day(in: latest.components.year + $0) }.first { $0 <= newest }.map { ($0, date.rest) }
    }
}

// MARK: Balances

private extension Page {
    /// A balance that moved by an amount proves the amount and which way it went.
    mutating func followBalances() {
        // Some list the newest first.
        let down = following(Array(rows.indices)), up = following(rows.indices.reversed())
        let found = up.count { $0.proven != nil } > down.count { $0.proven != nil } ? up : down
        guard found.contains(where: { $0.proven != nil }) else {
            // No balances, so a second amount is something else. A line without a date is too.
            let hasColumn = rows.count { $0.figures.count > 1 } * 2 > rows.count
            for index in rows.indices {
                rows[index].isLeftOut = rows[index].isDated == false
                // "USD 20.00 27.65" is what it cost there and what was charged here.
                if hasColumn == false, rows[index].figures.count == 2, rows[index].figures[0].currency.isEmpty == false, rows[index].figures[1].currency.isEmpty { rows[index].figures.removeFirst() }
            }
            return
        }
        rows = found
    }

    private func following(_ order: [Int]) -> [Row] {
        var result = rows
        var known: Int?
        var group: [Int] = []
        for index in order {
            group.append(index)
            guard rows[index].figures.count > 1, let after = rows[index].figures.last?.balance else { continue }
            result[index].hasBalance = true
            let amounts = group.map { (cents: result[$0].amountBeforeBalance, canBeLeftOut: rows[$0].isDated == false) }
            // Another account in the same file starts from a balance of its own.
            var outcome = known.map { Self.solve(amounts, from: [$0], to: after) } ?? .noStart
            if outcome.isSolved == false, balances.isEmpty == false {
                let other = Self.solve(amounts, from: balances, to: after)
                if other.isSolved || known == nil { outcome = other }
            }
            for (place, row) in group.enumerated() {
                switch outcome {
                case let .solved(ways):
                    result[row].proven = ways[place]
                    result[row].isLeftOut = ways[place] == nil
                case .wrong: result[row].isWrong = true
                case .noStart, .unclear: result[row].isLeftOut = rows[row].isDated == false
                }
            }
            (known, group) = (after, [])
        }
        for row in group { result[row].isLeftOut = rows[row].isDated == false }
        return result
    }

    private enum Outcome {
        /// `nil` for a line the balance does without.
        case solved([Direction?])
        case wrong, noStart, unclear

        var isSolved: Bool { if case .solved = self { true } else { false } }
    }

    /// Finds the one way these amounts lead from one balance to the next. Banks that
    /// print the balance once a day leave a few to add up.
    private static func solve(_ amounts: [(cents: Int, canBeLeftOut: Bool)], from starts: Set<Int>, to end: Int) -> Outcome {
        let ways = amounts.map { $0.canBeLeftOut ? 3 : 2 }
        var count = 1
        for way in ways {
            count *= way
            if count > 5000 { return .unclear }
        }
        var best: (leftOut: Int, code: Int, isOnly: Bool)?
        for code in 0..<count {
            var (rest, sum, leftOut) = (code, 0, 0)
            for index in ways.indices {
                let choice = rest % ways[index]
                rest /= ways[index]
                if choice == 0 { sum -= amounts[index].cents } else if choice == 1 { sum += amounts[index].cents } else { leftOut += 1 }
            }
            guard starts.contains(end - sum) else { continue }
            if let found = best, found.leftOut <= leftOut { best?.isOnly = found.isOnly && found.leftOut < leftOut } else { best = (leftOut, code, true) }
        }
        guard let best else { return .wrong }
        guard best.isOnly else { return .unclear }
        var rest = best.code
        return .solved(ways.map { way in
            defer { rest /= way }
            return [.out, .into, nil][rest % way]
        })
    }
}

private extension Row {
    var amountBeforeBalance: Int { figures.dropLast(hasBalance ? 1 : 0).last?.cents ?? 0 }
}

// MARK: Signs and headings

/// Which way the money went when no balance says so.
private struct Evidence {
    private let isCard: Bool
    /// Rows under each kind of heading, with and without a minus.
    private var counts: [Page.Heading: (minus: Int, none: Int)] = [:]
    private var marks: Set<Figure.Mark> = []
    private let minusIsOut: Bool

    init(_ page: Page) {
        isCard = page.isCard
        var signed: [(amount: Decimal, text: String)] = []
        for row in page.rows where row.isLeftOut == false {
            guard let amount = row.amount else { continue }
            marks.insert(amount.mark)
            guard amount.mark == .minus || amount.mark == .none else { continue }
            if amount.mark == .minus { counts[row.heading, default: (0, 0)].minus += 1 } else { counts[row.heading, default: (0, 0)].none += 1 }
            signed.append((amount.mark == .minus ? -1 : 1, row.text))
        }
        minusIsOut = StatementReader.spendingIsNegative(signed)
    }

    func direction(of row: Row, _ amount: Figure) -> Direction? {
        if amount.isUnclear { return nil }
        let isMinus = amount.mark == .minus
        switch amount.mark {
        case .credit, .plus: return .into
        case .debit: return .out
        case .minus, .none: break
        }
        if row.heading == .out || row.heading == .into {
            let own: Direction = row.heading == .out ? .out : .into, other: Direction = own == .out ? .into : .out
            let (minus, none) = counts[row.heading] ?? (0, 0)
            let (same, different) = isMinus ? (minus, none) : (none, minus)
            if different == 0 { return own }
            // Money going back is the odd one out under its heading.
            if isCard == false { return same == different ? nil : same > different ? own : other }
        }
        if isCard { return isMinus ? .into : row.heading == .unclear ? nil : .out }
        if marks.contains(.plus) { return isMinus ? .out : marks.contains(.minus) ? nil : .out }
        if marks.contains(.credit) || marks.contains(.debit) {
            return isMinus || marks.isSuperset(of: [.credit, .debit]) ? nil : marks.contains(.credit) ? .out : .into
        }
        guard marks.contains(.minus) else { return nil }
        return isMinus == minusIsOut ? .out : .into
    }
}
