import Foundation
import TallyCore

/// Reads a statement made for reading, such as a PDF. Banks lay these out as they like, so
/// the words on it prove little. What they all print is the balance it starts and ends
/// with. Lines that lead from the one to the other were read right, each with its sign, and
/// then only one question is left: whether a growing balance is good news, as in an
/// account, or money owed. What doesn't add up is counted or said, never guessed.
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
    /// Lines with a date and an amount that don't fit the balances.
    private(set) var unreadable = 0
    /// Everything between the first balance and the last was read.
    private(set) var isWhole = false

    var hasCharges: Bool { entries.contains { $0.amount > 0 } }

    /// Longer ones aren't transactions, and searching them takes too long.
    private static let longestLine = 1200
    /// Spaces, full stops, and the marks that point to a footnote.
    private static let ignored = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".*†‡⧫♦◊◆"))

    init(lines: [String], today: Day = .today()) throws {
        let lines = lines.filter { $0.utf8.count <= Self.longestLine }
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: Self.ignored) }.filter { $0.isEmpty == false }
        let page = try PrintedPage(lines, today: today)
        let sum = page.followed
        isWhole = sum.isWhole
        let runs = Dictionary(grouping: sum.steps.keys) { sum.steps[$0]?.run ?? 0 }.mapValues { rows in page.isOwed(rows.compactMap { row in sum.steps[row].map { (row, $0) } }) }
        // One without a date is from the day above it, unless other lines repeat theirs.
        let days = page.rows.filter(\.isDated).map(\.day), repeatsDays = zip(days, days.dropFirst()).contains { $0 == $1 }
        for (index, row) in page.rows.enumerated() {
            guard let step = sum.steps[index], let isOwed = runs[step.run] ?? nil, let day = row.day, row.isDated || repeatsDays == false else {
                if sum.steps[index] != nil || row.isDated && row.figures[max(0, row.figures.count - 2)].cents != 0 && sum.spare.contains(row.part) == false { unreadable += 1 }
                continue
            }
            let figure = row.figures[step.figure], money = Decimal(step.change) / 100
            entries.append(Entry(day: day, text: row.text, amount: isOwed ? money : -money, currency: figure.currency, sign: figure.sign))
        }
        if unreadable > 0 { isWhole = false }
    }
}

// MARK: Lines

/// The lines with an amount, and the balances and totals the statement prints.
struct PrintedPage {
    struct Row {
        let day: Day?
        /// Some banks print the date only once for everything on one day.
        let isDated: Bool
        let text: String
        /// Without the empty columns.
        let figures: [Figure]
        /// The part of the statement it's in, going by the headings.
        let part: Int
    }

    enum Item {
        case row(Int), balance(Int, isFirst: Bool)
    }

    private(set) var rows: [Row] = []
    private(set) var items: [Item] = []
    private(set) var (first, last): (Set<Int>, Set<Int>) = ([], [])
    /// "Total withdrawals 27.48", as `out`.
    private var totals: [Direction: Set<Int>] = [:]
    /// What can be charged without a date.
    private(set) var (interest, fees): (Set<Int>, Set<Int>) = ([], [])
    private var isCard = false

    private enum Direction {
        case out, into
    }

    init(_ lines: [String], today: Day) throws {
        let dates = StatementDates(lines, today: today)
        var parts: [String: Int] = [:]
        var part = 0
        var day: Day?
        // The amount can come a line or two after the date.
        var waiting: (day: Day, text: String, more: Int)?
        for line in lines {
            try Task.checkCancellation()
            let opening = dates.opening(line[...])
            // The day it was posted often comes second.
            let rest = opening.map { dates.opening($0.rest)?.rest ?? $0.rest } ?? line[...]
            let amounts = Figure.all(in: rest)
            for amount in amounts {
                if let isFirst = Self.balance(amount.label) {
                    items.append(.balance(amount.figure.balance, isFirst: isFirst))
                    if isFirst { first.insert(amount.figure.balance) } else { last.insert(amount.figure.balance) }
                } else if opening == nil, amount.figure.cents > 0 {
                    if let direction = Self.direction(amount.label) { totals[direction, default: []].insert(amount.figure.cents) }
                    if amount.label.contains(Self.interest) { interest.insert(amount.figure.cents) } else if amount.label.contains(Self.fee) { fees.insert(amount.figure.cents) }
                }
            }
            if amounts.contains(where: { Self.balance($0.label) != nil }) || rest.contains(Self.due) { continue }
            if opening == nil, let heading = Self.heading(line) {
                part = parts[heading, default: parts.count + 1]
                parts[heading] = part
            }
            guard let opened = amounts.first else {
                if let opening {
                    waiting = rest.contains(Self.range) == false && dates.isUsual(line) ? (opening.day, String(rest), 0) : nil
                } else if let old = waiting {
                    waiting = old.more < 2 ? (old.day, old.text + " " + line, old.more + 1) : nil
                }
                continue
            }
            // Amounts at the end belong together. One in the middle has something else after it.
            let ending = Figure.trailing(amounts, in: rest)
            var text = (ending.first ?? opened).before.trimmingCharacters(in: .whitespaces)
            if let old = waiting, opening == nil { text = (old.text + " " + text).trimmingCharacters(in: .whitespaces) }
            let isDated = opening != nil || waiting != nil
            // One with a date that can't be read isn't from the same day as the line above it.
            let isLost = isDated == false && dates.looksDated(line)
            day = opening?.day ?? waiting?.day ?? (isLost ? nil : day)
            waiting = nil
            let figures = (ending.isEmpty ? [opened] : ending).map(\.figure)
            // "Dec 28 884.51 Jan 2 2,884.51" is what was left on each day.
            guard text.isEmpty == false, text.prefixMatch(of: Self.amount) == nil, isDated || isLost || day != nil && text.contains(where: \.isLetter) else { continue }
            items.append(.row(rows.count))
            let columns = figures.dropLast()
            rows.append(Row(day: day, isDated: isDated, text: text, figures: (columns.contains { $0.cents != 0 } ? columns.filter { $0.cents != 0 } : columns.prefix(1)) + figures.suffix(1), part: part))
        }
        // With two statements in one file, it can't tell which one is the card's.
        isCard = first.count < 2 && Self.isCard(lines)
    }

    // MARK: Words

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let opens = /(?i)(\b(opening|previous|beginning|starting|prior)( [a-z]+){0,2} balance|\bbalance( brought)? forward|\bbrought forward|\bbalance (from|on|at)( your| the)? (last|previous) (statement|bill))\b/
    nonisolated(unsafe) private static let closes = /(?i)(\b(closing|ending|final|new|current|statement)( [a-z]+){0,2} balance|\bcarried forward)\b/
    /// "on December 16, 2025"
    nonisolated(unsafe) private static let when = /(?i)^( (on|as of|at|for|of|is))?( [a-z]{3,9}\.? \d{1,2}(,? \d{4})?| \d{1,2} [a-z]{3,9}( \d{4})?| \d{1,4}[\/.-]\d{1,2}[\/.-]\d{1,4})?[ :=$]*$/
    nonisolated(unsafe) private static let interest = /(?i)^ ?(total )?(interest charged?|finance charges?)\b/
    nonisolated(unsafe) private static let fee = /(?i)\bfees?\b/
    nonisolated(unsafe) private static let due = /(?i)\b(payment|amount) due\b|\bminimum payment\b/
    nonisolated(unsafe) private static let range = /^([-–—]|to\b|through\b)/
    nonisolated(unsafe) private static let amount = /[$€£]?[\d,]+\.\d{2}(\s|$)/

    /// Whether the words by an amount call it the balance at the start, or the one at the end.
    private static func balance(_ label: Substring) -> Bool? {
        guard label.localizedCaseInsensitiveContains("balance") || label.localizedCaseInsensitiveContains("forward") else { return nil }
        if let match = label.matches(of: opens).last, label[match.range.upperBound...].contains(when) { return true }
        if let match = label.matches(of: closes).last, label[match.range.upperBound...].contains(when) { return false }
        return nil
    }

    private static let intoWords: Set<Substring> = ["deposits", "additions", "credits"]
    private static let outWords: Set<Substring> = ["withdrawals", "purchases", "subtractions", "deductions", "debits", "charges", "checks", "cheques"]
    private static let plainWords: Set<Substring> = ["total", "totals", "new", "other", "all", "and", "of", "your", "from", "into", "to", "this", "period", "account", "payments", "electronic", "atm", "debit", "card"]
    private static let headings: Set<Substring> = intoWords.union(outWords).union(["payments", "fees", "interest", "transactions", "activity", "advances", "transfers", "adjustments", "balances"])

    private static func words(_ text: some StringProtocol) -> [Substring] { text.lowercased().split { $0.isLetter == false }.map { $0 } }

    /// "Deposits and other additions" came in and "Purchases" went out. Only when every word is
    /// understood, since fees can be refunded and deposits returned.
    private static func direction(_ label: Substring) -> Direction? {
        let words = words(label), plain = words.joined(separator: " ")
        if ["money in", "total money in", "paid in", "total paid in"].contains(plain) { return .into }
        if ["money out", "total money out", "paid out", "total paid out"].contains(plain) { return .out }
        guard words.allSatisfy({ intoWords.contains($0) || outWords.contains($0) || plainWords.contains($0) }) else { return nil }
        let (isInto, isOut) = (words.contains(where: intoWords.contains), words.contains(where: outWords.contains))
        return isInto == isOut ? nil : isInto ? .into : .out
    }

    /// Only tells the parts of a statement apart. What it says proves nothing.
    private static func heading(_ line: String) -> String? {
        guard line.utf8.count < 100 else { return nil }
        let words = words(line).filter { $0 != "continued" }
        return words.count <= 8 && words.contains(where: headings.contains) ? words.joined(separator: " ") : nil
    }

    /// Cards have to print the smallest payment and the limit. An account that can be overdrawn may too.
    private static func isCard(_ lines: [String]) -> Bool {
        let short = lines.filter { $0.utf8.count < 60 }
        return short.contains { $0.contains(/(?i)minimum payment/) } && short.contains { $0.contains(/(?i)credit limit|credit line|available credit/) }
            && short.contains { $0.contains(/(?i)overdraft|withdrawal|deposit|checking|chequing|current account/) } == false
    }

    // MARK: Which way is out

    /// Whether these rows make up a balance the person owes, going by what the statement says
    /// about either side of it. `nil` when nothing does, or two things disagree.
    func isOwed(_ steps: [(row: Int, step: PrintedSum.Step)]) -> Bool? {
        var votes: Set<Bool> = isCard ? [true] : []
        // A printed total that one side adds up to, altogether or in one part.
        let (up, down) = (sums(steps.filter { $0.step.change > 0 }), sums(steps.filter { $0.step.change < 0 }))
        for (direction, printed) in totals {
            if up.subtracting(down).isDisjoint(with: printed) == false { votes.insert(direction == .out) }
            if down.subtracting(up).isDisjoint(with: printed) == false { votes.insert(direction == .into) }
        }
        var said: [Bool: Set<String>] = [:]
        for (row, step) in steps {
            let mark = rows[row].figures[step.figure].mark
            if mark == .credit || mark == .debit { votes.insert((mark == .debit) == (step.change > 0)) }
            if said.count < 2, let word = rows[row].says { said[word.isOut == (step.change > 0), default: []].insert(word.who) }
        }
        // Any one of them can be a refund.
        if said.count == 1, let (vote, who) = said.first, who.count >= 3 || isCard && vote == false { votes.insert(vote) }
        return votes.count == 1 ? votes.first : nil
    }

    private func sums(_ steps: [(row: Int, step: PrintedSum.Step)]) -> Set<Int> {
        let parts = Dictionary(grouping: steps) { rows[$0.row].part }.values.map { $0 }
        return Set((parts + [steps]).map { $0.reduce(0) { $0 + abs($1.step.change) } }).subtracting([0])
    }
}

private extension PrintedPage.Row {
    nonisolated(unsafe) private static let back = /(?i)\b(refund|return|returned|reversal|reversed|credit)\b/
    nonisolated(unsafe) private static let into = /(?i)\b(payroll|salary|direct deposit|payment received|payment[ -]+thank you)\b/
    nonisolated(unsafe) private static let out = /(?i)\b(withdrawal|debit card purchase)\b/

    /// Which way it went, going by who it's with: Netflix is paid, and a salary comes in.
    var says: (who: String, isOut: Bool)? {
        guard text.contains(Self.back) == false else { return nil }
        if let match = text.firstMatch(of: Self.into) { return (match.1.lowercased(), false) }
        if let match = text.firstMatch(of: Self.out) { return (match.1.lowercased(), true) }
        guard let service = ServiceCatalog.standard.service(matching: Descriptor(text)), [.subscription, .bill, .usage].contains(service.kind) else { return nil }
        return (service.id, true)
    }
}
