import Foundation
import TallyCore

/// Reads a statement made for reading, such as a PDF. A line with a date and an amount
/// is a transaction, and the statement itself has to say which way the money went: a
/// balance that moved by it, a total it adds up to, a sign, or the heading above it.
/// Anything else with a date and an amount is counted, so the person hears that
/// something may be missing.
struct PrintedStatement {
    struct Entry {
        let day: Day
        let text: String
        /// Above zero for money that went out.
        let amount: Decimal
        /// "CAD", or "€", when the statement prints one by the amount.
        let currency: String
        let sign: String
    }

    private(set) var entries: [Entry] = []
    private(set) var unreadable = 0

    var hasCharges: Bool { entries.contains { $0.amount > 0 } }

    /// Longer ones aren't transactions, and searching them takes too long.
    private static let longestLine = 300

    init(lines: [String], today: Day = .today()) throws {
        let (short, long) = (lines.filter { $0.utf8.count <= Self.longestLine * 4 }, lines.filter { $0.utf8.count > Self.longestLine * 4 })
        unreadable = long.count { PrintedDate(leading: $0.prefix(40), isDayFirst: false) != nil }
        var page = try Page(short.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: Self.ignored) }.filter { $0.isEmpty == false }, today: today)
        page.followBalances()
        let evidence = Evidence(page)
        unreadable += page.lost
        for row in page.rows where row.isLeftOut == false {
            if let amount = row.amount, amount.cents == 0 { continue }
            guard let day = row.day, let amount = row.amount, let direction = row.proven ?? row.addsUp ?? evidence.direction(of: row, amount) else {
                unreadable += 1
                continue
            }
            let money = Decimal(amount.cents) / 100
            entries.append(Entry(day: day, text: row.text, amount: direction == .out ? money : -money, currency: amount.currency, sign: amount.sign))
        }
    }

    /// Spaces, and the marks that point to a footnote.
    private static let ignored = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*†‡⧫♦◊◆"))
}

private enum Direction {
    case out, into

    var opposite: Direction { self == .out ? .into : .out }
}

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
    nonisolated(unsafe) private static let ending = /(?:^|\s)([-−+(]?\s?(?:[$€£]|USD|CAD|EUR|GBP|AUD|NZD|CHF)?\s?[-−]?(\d{1,3}(?:[.,]?\d{3})*)([.,])\d{2}\)?[-−]?(?:\s?(?:€|EUR))?(?:\s?(?:CR|DR|OD|D))?)\s*$/
    /// No amount is longer than this.
    private static let longest = 48

    /// The decimal marks that this statement writes thousands for with a mark of their own, as in 1,234.56.
    static func grouped(in lines: [String]) -> Set<Substring> {
        Set((lines.contains { $0.contains(/\d,\d{3}\.\d{2}/) } ? ["."] : []) + (lines.contains { $0.contains(/\d\.\d{3},\d{2}/) } ? [","] : []))
    }

    /// The amounts a line ends with, and what comes before them.
    static func trailing(in line: Substring, grouped: Set<Substring> = []) -> (text: Substring, figures: [Figure]) {
        var text = line
        var figures: [Figure] = []
        while figures.count < 4 {
            let end = text.suffix(longest)
            guard let match = end.firstMatch(of: ending), match.range.lowerBound > end.startIndex || end.startIndex == text.startIndex else { break }
            let written = match.1
            let digits = written.filter(\.isNumber)
            guard digits.count <= 11, let cents = Int(digits) else { break }
            text = text[..<match.range.lowerBound]
            let mark: Mark = written.hasSuffix("CR") ? .credit : written.hasSuffix("D") || written.hasSuffix("DR") ? .debit : written.contains("+") ? .plus : written.contains { "-−(".contains($0) } ? .minus : .none
            let before = text.reversed().prefix { $0.isWhitespace == false }
            figures.insert(Figure(
                cents: cents, mark: mark, sign: written.first { "€£".contains($0) }.map(String.init) ?? "", currency: codes.first(where: written.contains) ?? "",
                isUnclear: match.2.count == 3 && written.first?.isNumber == true && (1...3).contains(before.count) && before.allSatisfy(\.isNumber) && grouped.contains(match.3) == false
            ), at: 0)
        }
        return (text, figures)
    }
}

// MARK: Lines

private struct Row {
    /// `nil` when nothing says which year it was.
    let day: Day?
    /// Some banks print the date only once for everything on one day.
    let isDated: Bool
    /// The amount came on the same line as the date. Otherwise only a sum can vouch for it.
    let isWhole: Bool
    let text: String
    var figures: [Figure]
    let heading: Page.Heading
    /// What the balances say about it, and what the total under it says.
    var proven: Direction?
    var addsUp: Direction?
    /// The balances don't fit it, so something was misread.
    var isWrong = false
    /// The balances fit without it, or it is a figure somewhere on the page.
    var isLeftOut = false
    /// Comes right under a transaction, without a date of its own.
    let isUnderOne: Bool

    /// The balance comes last.
    var amount: Figure? { isWrong || figures.count > 1 && proven == nil && hasBalance == false ? nil : figures.dropLast(hasBalance ? 1 : 0).last }
    var hasBalance = false
}

private struct Page {
    enum Heading { case none, unclear, out, into, balances }

    var rows: [Row] = []
    /// Lines with a date and an amount that nothing could be made of.
    private(set) var lost = 0
    /// Printed by themselves, such as the one the statement starts with.
    var balances: Set<Int> = []
    /// Cards have to print the smallest payment and the limit.
    let isCard: Bool
    /// What the words around the transactions fit: a card, an account, both or neither.
    let fitsCard: Bool, fitsAccount: Bool

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let total = /(?i)^(sub)?totals?($|:| (new|fees|interest|deposits|withdrawals|purchases|charges|payments|credits|debits|other|money|amount|for|of|due|paid|spent)\b)/
    nonisolated(unsafe) private static let notOne = /(?i)\b(payment|amount) due\b|\bminimum payment\b|\bcredit (limit|line)\b|\bavailable credit\b|\b(exchange|conversion|interest) rate\b/
    nonisolated(unsafe) private static let range = /([-–—]|to\b|through\b)\s*/
    nonisolated(unsafe) private static let dash = /[-–—]\s+(?=[A-Za-z])/
    nonisolated(unsafe) private static let firstAmount = /[$€£]?[\d,]+\.\d{2}\s/
    nonisolated(unsafe) private static let anyAmount = /(?:^|\s)[-−+(]?[$€£]?[\d.,]*\d[.,]\d{2}\)?(?=\s|$)/
    /// "Primary Share Savings", but not "to savings".
    nonisolated(unsafe) private static let nextAccount = /(?i)^(?!.*\b(to|from|transfer|payment)\b)(\S+ ){0,4}(savings|checking|chequing|money market)( account)?$/
    nonisolated(unsafe) private static let share = /\s*(\d{1,2})%$/

    init(_ lines: [String], today: Day) throws {
        let dates = DateReader(lines, today: today)
        let grouped = Figure.grouped(in: lines)
        // The small print of a card talks about deposits as well.
        let words = lines.filter { $0.count { $0 == " " } < 8 && dates.opening($0[...]) == nil }.joined(separator: "\n").lowercased()

        var (heading, day, lost) = (Heading.none, nil as Day?, 0)
        // A line with a date can go on below before its amount comes.
        var waiting: (text: String, more: Int, isInTable: Bool)?
        // How many lines ago the last transaction and the last heading were.
        var (sinceOne, sinceHeading) = (99, 99)
        func giveUp() {
            if waiting?.isInTable == true { lost += 1 }
            waiting = nil
        }
        for line in lines {
            try Task.checkCancellation()
            (sinceOne, sinceHeading) = (sinceOne + 1, sinceHeading + 1)
            let opening = dates.opening(line[...])
            // The day it was posted often comes second.
            var rest = opening.map { dates.opening($0.rest)?.rest ?? $0.rest } ?? line[...]
            if let dash = rest.prefixMatch(of: Self.dash) { rest = rest[dash.range.upperBound...] }
            var (text, figures) = Figure.trailing(in: rest, grouped: grouped)
            var name = text.trimmingCharacters(in: .whitespaces)
            if let opening {
                giveUp()
                // "Dec 16 - Jan 15" is what the statement covers.
                if let range = opening.rest.prefixMatch(of: Self.range), dates.opening(opening.rest[range.range.upperBound...]) != nil {
                    if figures.isEmpty == false { lost += 1 }
                    continue
                }
            }
            let isTotal = opening == nil ? name.lowercased().hasPrefix("total") || name.lowercased().hasPrefix("subtotal") : name.contains(Self.total)

            if figures.isEmpty {
                if let opening {
                    day = opening.day
                    if name.contains(Self.anyAmount) {
                        if isTotal == false, name.contains(Self.notOne) == false, Self.isBalance(name) == false { lost += 1 }
                    } else if name.count(where: \.isLetter) >= 2 {
                        waiting = (name, 0, sinceOne <= 3 || sinceHeading <= 2)
                    }
                } else if let old = waiting, old.more < 2 {
                    waiting = (old.text + " " + line, old.more + 1, old.isInTable)
                    // It could be the next heading just as well.
                    if Self.heading(line) != nil { heading = .unclear }
                } else {
                    giveUp()
                    if let found = Self.heading(line) { (heading, sinceHeading) = (found, 0) } else if line.contains(Self.nextAccount) { heading = .unclear }
                }
                continue
            }
            if Self.isBalance(name) {
                balances.formUnion(figures.map(\.balance))
                // A card's, or a pair of shoes.
                if opening != nil, name.lowercased() == "new balance" { lost += 1 }
                giveUp()
                continue
            }
            if isTotal || name.contains(Self.notOne) || opening == nil && name.localizedCaseInsensitiveContains("balance") {
                giveUp()
                // It comes at the end of the lines it adds up.
                if isTotal, opening == nil {
                    if let own = Self.heading(name)?.direction { Self.addUp(&rows, to: figures, own) }
                    heading = .none
                }
                continue
            }
            // "Dec 28 884.51 Jan 2 2,884.51" is what was left on each day.
            if opening != nil, let first = name.prefixMatch(of: Self.firstAmount), dates.opening(name[first.range.upperBound...]) != nil {
                heading = .balances
                continue
            }
            let hasName = name.count(where: \.isLetter) >= 2
            if hasName == false, opening != nil || waiting == nil {
                if opening != nil, heading != .balances { lost += 1 }
                continue
            }
            // Apple Card puts "3% $0.33", the cash back, before the amount.
            if figures.count == 2, let share = name.firstMatch(of: Self.share), let percent = Int(share.1), abs(figures[0].cents * 100 - percent * figures[1].cents) <= 100 {
                name = String(name[..<share.range.lowerBound])
                figures.removeFirst()
            }
            if let opening { day = opening.day }
            // Two columns side by side, or a remark in the margin.
            if name.contains(Self.anyAmount) {
                if opening != nil || waiting != nil { lost += 1 }
                waiting = nil
                continue
            }
            let isLate = waiting != nil
            if let old = waiting { name = (old.text + " " + name).trimmingCharacters(in: .whitespaces) }
            waiting = nil
            // American Express says what a meal was for right under it, with the same amount.
            let isDetail = figures.count == 1 && rows.last?.figures.count == 1 && rows.last?.figures.first?.cents == figures[0].cents && rows.last?.text != name
            let (isDated, isUnderOne) = (opening != nil || isLate, opening == nil && sinceOne <= 2 && isDetail == false)
            rows.append(Row(day: day, isDated: isDated, isWhole: opening != nil, text: name, figures: figures, heading: heading, isUnderOne: isUnderOne))
            if isDated || isUnderOne { sinceOne = 0 }
        }
        giveUp()
        self.lost = lost
        // A credit line can belong to an account too, and there a minus is what Netflix took.
        let known = rows.prefix(300).filter { $0.heading == .none && $0.stated == .out && $0.figures.first?.mark != .debit }
        let isTakenWithMinus = known.count { $0.figures.first?.mark == .minus } * 2 > known.count
        fitsAccount = words.contains(/overdraft|withdrawal|deposit|checking|chequing|current account/)
        fitsCard = isTakenWithMinus == false && words.contains(/minimum payment|credit limit|credit line|available credit|payment due|credit card/)
        isCard = fitsCard && fitsAccount == false && words.contains("minimum payment") && words.contains(/credit limit|credit line|available credit/)
    }

    // MARK: Totals

    /// Amounts that make up the printed total under them went the way it says, and one with the other sign went back.
    private static func addUp(_ rows: inout [Row], to totals: [Figure], _ own: Direction) {
        var sum = 0
        for index in rows.indices.reversed() where rows[index].isDated {
            guard rows[index].addsUp == nil, rows[index].figures.count == 1, let figure = rows[index].figures.first, rows[index].heading.direction != own.opposite else { return }
            sum += figure.balance
            guard sum != 0, totals.contains(where: { $0.cents == abs(sum) }) else { continue }
            for place in index..<rows.count where rows[place].isDated {
                rows[place].addsUp = ((rows[place].figures.first?.balance ?? 0) < 0) == (sum < 0) ? own : own.opposite
            }
            return
        }
    }

    private static let balanceWords: Set<String> = [
        "opening", "closing", "beginning", "ending", "starting", "previous", "new", "current", "available", "statement", "ledger", "final", "last", "daily", "average", "outstanding",
        "brought", "carried", "forward", "balance", "balances", "account", "your", "the", "this", "on", "as", "of", "at", "from", "to", "and", "total", "period", "month", "usd", "cad", "eur", "gbp"
    ]

    /// "Opening balance on December 16", but not "Balance Meditation App".
    private static func isBalance(_ text: String) -> Bool {
        let words = text.lowercased().split { $0.isLetter == false }
        guard words.contains(where: { $0.hasPrefix("balance") }) || words.contains("forward") && words.contains(where: { ["brought", "carried"].contains($0) }) else { return false }
        return words.allSatisfy { balanceWords.contains(String($0)) || PrintedDate.isMonth($0) }
    }

    // MARK: Headings

    private static let intoWords: Set<String> = ["deposit", "deposits", "additions", "credits"]
    private static let outWords: Set<String> = [
        "withdrawal", "withdrawals", "purchase", "purchases", "subtractions", "deductions", "debits", "charges", "fees", "advances", "checks", "cheques", "charged"
    ]
    private static let otherWords: Set<String> = [
        "payment", "payments", "received", "money", "in", "out", "paid", "and", "other", "your", "account", "card", "electronic", "atm", "debit", "new", "cash", "interest", "standard",
        "transactions", "transaction", "activity", "detail", "details", "date", "of", "description", "amount", "balance", "posted", "posting", "continued", "adjustments", "service", "this", "period", "the",
        "banking", "online", "direct", "transfer", "transfers", "merchant", "category", "total", "totals", "subtotal", "for", "daily", "ending", "ledger"
    ]

    /// "Deposits and additions", "Purchases": which way the money under it went. Tally only
    /// goes by one it understands every word of. After "Security deposit" anything may follow.
    private static func heading(_ whole: String) -> Heading? {
        // "SAM SMITH #1234: Transactions"
        let line = whole.split(separator: ":").last ?? ""
        guard line.contains(where: \.isNumber) == false else { return nil }
        let words = line.lowercased().split { $0.isLetter == false }.map(String.init)
        let text = words.joined(separator: " ")
        let isInto = words.contains(where: intoWords.contains) || text.contains(/\b(payments received|money in|paid in)\b/)
        let isOut = words.contains(where: outWords.contains) || text.contains(/\b(money out|paid out)\b|\bmoney in out\b/)
        guard words.isEmpty == false, words.allSatisfy({ intoWords.contains($0) || outWords.contains($0) || otherWords.contains($0) }) else { return (isInto || isOut) && words.count <= 8 ? .unclear : nil }
        if isInto != isOut { return isInto ? .into : .out }
        // The top of a table with money going both ways, or payments made or received.
        if isInto || words.contains("payments") { return .unclear }
        if words.contains("balance") { return words.contains("daily") || Set(words).isSubset(of: ["date", "balance", "amount"]) ? .balances : .unclear }
        return words.contains { ["transactions", "activity"].contains($0) } ? Heading.none : nil
    }
}

private extension Page.Heading {
    var direction: Direction? { self == .out ? .out : self == .into ? .into : nil }
}

// MARK: Dates

/// Reads the dates of one statement, with what the whole of it says about their order and year.
private struct DateReader {
    private let isDayFirst: Bool
    /// The day it was made, for dates without a year. `nil` when it doesn't say.
    private let latest: Day?
    private var hasShortYears = false

    nonisolated(unsafe) private static let numbers = /(\d{1,2})[\/.-](\d{1,2})(?!\d)/
    nonisolated(unsafe) private static let ownDate = /(?i)statement|closing|billing/

    init(_ lines: [String], today: Day) {
        let isDayFirst = Self.isDayFirst(lines)
        self.isDayFirst = isDayFirst
        let dates = lines.filter { $0.localizedCaseInsensitiveContains("sort code") == false }
            .map { line in (line: line, days: PrintedDate.days(in: line, isDayFirst: isDayFirst).filter { $0 <= today }) }.filter { $0.days.isEmpty == false }
        // An offer can end a year later, so its own dates go first.
        let own = dates.filter { $0.line.contains(Self.ownDate) || $0.days.count == 2 && (5...100).contains(abs($0.days[0] - $0.days[1])) }
        let days = (own.isEmpty ? dates : own).flatMap(\.days)
        latest = days.max().flatMap { last in last - (days.min() ?? last) <= 300 ? last : nil }
        // "28 Dec 25" on every line is a year. On one of them it may be 24 Hour Fitness.
        let years = lines.compactMap { line -> Int?? in
            guard let date = PrintedDate(leading: line[...], isDayFirst: isDayFirst), date.year == nil, Figure.trailing(in: date.rest).figures.isEmpty == false else { return nil }
            return .some(date.withShortYear?.year)
        }
        hasShortYears = years.count >= 3 && years.allSatisfy { $0 != nil } && Set(years).count <= 2
    }

    /// Settled by days above 12 anywhere, then by which order keeps the lines close
    /// together, or else by how the person's own country writes it.
    private static func isDayFirst(_ lines: [String]) -> Bool {
        let pairs = lines.compactMap { line -> (Int, Int)? in
            guard let match = line.prefixMatch(of: numbers), let one = Int(match.1), let two = Int(match.2), max(one, two) <= 31, (1...12).contains(min(one, two)) else { return nil }
            return Figure.trailing(in: line[match.range.upperBound...]).figures.isEmpty ? nil : (one, two)
        }
        let all = pairs + lines.flatMap(PrintedDate.pairs)
        let first = all.count { $0.0 > 12 && $0.1 <= 12 }, second = all.count { $0.1 > 12 && $0.0 <= 12 }
        if first != second { return first > second }
        let days = zip(pairs, pairs.dropFirst()).reduce(0) { $0 + abs(($1.0.1 - $1.1.1) * 31 + $1.0.0 - $1.1.0) }
        let months = zip(pairs, pairs.dropFirst()).reduce(0) { $0 + abs(($1.0.0 - $1.1.0) * 31 + $1.0.1 - $1.1.1) }
        return days == months ? PrintedDate.isDayFirstHere : days < months
    }

    /// The date a line opens with, and what follows it.
    func opening(_ text: Substring) -> (day: Day?, rest: Substring)? {
        guard var date = PrintedDate(leading: text, isDayFirst: isDayFirst) else { return nil }
        if hasShortYears, let full = date.withShortYear { date = full }
        if let year = date.year { return date.day(in: year).map { ($0, date.rest) } }
        guard let latest else { return date.day(in: 2000).map { _ in (nil, date.rest) } }
        // The last time that day came round before the statement was made. One posted a few days after still counts.
        let newest = latest.adding(days: 7)
        return [1, 0, -1, -2].lazy.compactMap { date.day(in: latest.components.year + $0) }.first { $0 <= newest }.map { ($0, date.rest) }
    }
}

// MARK: Balances

private extension Page {
    /// A balance that moved by an amount proves the amount and which way it went.
    mutating func followBalances() {
        let down = following(Array(rows.indices)), up = following(rows.indices.reversed())
        // Some list the newest first. The dates say so, or else what adds up.
        let days = rows.filter(\.isDated).compactMap(\.day)
        let rises = zip(days, days.dropFirst()).count { $0 < $1 }, falls = zip(days, days.dropFirst()).count { $0 > $1 }
        let (one, other) = (down.count { $0.proven != nil }, up.count { $0.proven != nil })
        var found = rises != falls ? (falls > rises ? up : down) : other > one ? up : down
        if rises == falls, one == other, down.map(\.proven) != up.map(\.proven) { found.indices.forEach { found[$0].isWrong = true } }
        guard found.contains(where: { $0.proven != nil }) else {
            // No balances, so a second amount is something else.
            let hasColumn = rows.count { $0.figures.count > 1 } * 2 > rows.count
            for index in rows.indices {
                rows[index].isLeftOut = rows[index].isDated == false && rows[index].isUnderOne == false
                // "USD 20.00 27.65" is what it cost there and what was charged here.
                if hasColumn == false, rows[index].figures.count == 2, rows[index].figures[0].currency.isEmpty == false, rows[index].figures[1].currency.isEmpty { rows[index].figures.removeFirst() }
            }
            return
        }
        rows = found
        // On a card the balance is what the person owes, so spending makes it grow.
        if fitsCard, fitsAccount == false { for index in rows.indices { rows[index].proven = rows[index].proven?.opposite } }
        // If the signs, the headings or a Netflix payment say otherwise, it's another kind of balance.
        let checks = rows.filter { $0.proven != nil }.prefix(300).compactMap { row in row.stated.map { $0 == row.proven } }
        let (agree, disagree) = (checks.count { $0 }, checks.count { $0 == false })
        if disagree > agree || fitsCard && fitsAccount && agree <= disagree { for index in rows.indices where rows[index].proven != nil { (rows[index].proven, rows[index].isWrong) = (nil, true) } }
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
                case .noStart, .unclear: result[row].isLeftOut = rows[row].isDated == false && rows[row].isUnderOne == false
                }
            }
            (known, group) = (after, [])
        }
        for row in group { result[row].isLeftOut = rows[row].isDated == false && rows[row].isUnderOne == false }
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

    /// Which way it went by anything but the balance.
    var stated: Direction? {
        switch amount?.mark {
        case .credit, .plus: return .into
        case .debit: return .out
        default: break
        }
        if let direction = heading.direction { return direction }
        let kind = ServiceCatalog.standard.service(matching: Descriptor(text))?.kind
        return kind == .subscription || kind == .bill || kind == .usage ? .out : nil
    }
}

// MARK: Signs and headings

/// Which way the money went when nothing adds up to say so.
private struct Evidence {
    private let isCard: Bool
    /// Rows under each kind of heading, with and without a minus.
    private var counts: [Page.Heading: (minus: Int, none: Int)] = [:]
    private var marks: Set<Figure.Mark> = []
    /// `nil` when nothing settles what a minus means here.
    private var minusIsOut: Bool?

    init(_ page: Page) {
        isCard = page.isCard
        let signed = page.rows.compactMap { row in row.isLeftOut ? nil : row.amount.map { (row: row, mark: $0.mark) } }
        marks = Set(signed.map(\.mark))
        let plain = signed.filter { $0.mark == .minus || $0.mark == .none }
        for (row, mark) in plain {
            if mark == .minus { counts[row.heading, default: (0, 0)].minus += 1 } else { counts[row.heading, default: (0, 0)].none += 1 }
        }
        // The lines that are settled in another way show it.
        let settled = plain.compactMap { row, mark in (row.proven ?? row.addsUp ?? byHeading(row, isMinus: mark == .minus)).map { (isMinus: mark == .minus, isOut: $0 == .out) } }
        if settled.isEmpty {
            // An account shows spending with a minus and a card shows payments with one. The services Tally knows can tell too.
            let known = plain.prefix(600).filter { $0.row.stated == .out }
            let minus = known.count { $0.mark == .minus }
            minusIsOut = page.fitsCard != page.fitsAccount ? page.fitsAccount : minus * 2 == known.count ? nil : minus * 2 > known.count
        } else {
            let isOut = settled.contains { $0.isMinus && $0.isOut }, isInto = settled.contains { $0.isMinus && $0.isOut == false }
            // Without a minus it has to be the other way round.
            minusIsOut = isOut == isInto || settled.contains { $0.isMinus == false && $0.isOut == isOut } ? nil : isOut
        }
    }

    func direction(of row: Row, _ amount: Figure) -> Direction? {
        guard row.isWhole, amount.isUnclear == false else { return nil }
        let isMinus = amount.mark == .minus
        switch amount.mark {
        case .credit, .plus: return .into
        case .debit: return .out
        case .minus, .none: break
        }
        if row.heading.direction != nil { return byHeading(row, isMinus: isMinus) }
        if isCard { return isMinus ? .into : row.heading == .none ? .out : nil }
        if marks.contains(.plus) { return isMinus ? .out : marks.contains(.minus) ? nil : .out }
        if marks.contains(.credit) || marks.contains(.debit) {
            return isMinus || marks.isSuperset(of: [.credit, .debit]) ? nil : marks.contains(.credit) ? .out : .into
        }
        guard marks.contains(.minus), let minusIsOut else { return nil }
        return isMinus == minusIsOut ? .out : .into
    }

    private func byHeading(_ row: Row, isMinus: Bool) -> Direction? {
        guard let own = row.heading.direction else { return nil }
        if isCard { return isMinus ? .into : own }
        let (minus, none) = counts[row.heading] ?? (0, 0)
        let (same, different) = isMinus ? (minus, none) : (none, minus)
        // Payments with a minus too, so this may be money that came back.
        if different == 0 { return own == .out && isMinus && (counts[.into]?.minus ?? 0) > 0 ? nil : own }
        // Money going back is the odd one out under its heading.
        return same == different ? nil : same > different ? own : own.opposite
    }
}
