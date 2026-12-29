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
        /// What else is printed with it.
        let memo: String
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
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: Self.ignored) }
        let page = try PrintedPage(lines, today: today)
        let sum = page.followed
        isWhole = sum.isWhole && page.isSeveral == false
        var runs: [Int: Bool] = [:]
        for (run, rows) in Dictionary(grouping: sum.steps.keys, by: { sum.steps[$0]?.run ?? 0 }) {
            let steps = rows.compactMap { row in sum.steps[row].map { (row, $0) } }
            runs[run] = page.isOwed(steps, through: sum.balances[run])
            if let isOwed = runs[run], page.isShort(steps, isOwed: isOwed, through: sum.balances[run]) { isWhole = false }
        }
        // One without a date is from the day above it, unless other lines repeat theirs.
        let days = page.rows.filter(\.isDated).map(\.day), repeatsDays = zip(days, days.dropFirst()).contains { $0 == $1 }
        for (index, row) in page.rows.enumerated() {
            guard let step = sum.steps[index], let isOwed = runs[step.run], let day = row.day, row.isDated || repeatsDays == false else {
                if sum.steps[index] != nil || row.isDated && row.figures[max(0, row.figures.count - 2)].cents != 0 && sum.spare.contains(row.part) == false { unreadable += 1 }
                continue
            }
            let figure = row.figures[step.figure], money = Decimal(step.change) / 100
            let amount = isOwed ? money : -money
            // Something was bought, and it can't tell what.
            guard row.isNamed || amount < 0 else { unreadable += 1; continue }
            entries.append(Entry(day: day, text: row.text, memo: row.memo, amount: amount, currency: figure.currency, sign: figure.sign))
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
        /// What names it.
        fileprivate(set) var text: String
        fileprivate(set) var memo = ""
        fileprivate(set) var isNamed = true
        /// Its own line only said how it was paid.
        fileprivate(set) var isAnnounced = false
        /// Without the empty columns.
        let figures: [Figure]
        /// The part of the statement it's in, going by the headings.
        let part: Int
    }

    enum Item {
        /// `isCarried` for one that goes from page to page, or from an earlier statement.
        case row(Int), balance(Int, isFirst: Bool, isCarried: Bool)
    }

    private(set) var rows: [Row] = []
    private(set) var items: [Item] = []
    private(set) var (first, last): (Set<Int>, Set<Int>) = ([], [])
    /// "Total withdrawals 27.48", as `out`, and the balance its account opened with.
    private var totals: [(direction: Direction, cents: Int, opening: Int?)] = []
    private var opened: Int?
    private var openedAt = 0
    private var closedAt: Int?
    /// What can be charged without a date.
    private(set) var (interest, fees): (Set<Int>, Set<Int>) = ([], [])
    private var isCard = false
    /// Statements from different times in one file. They can write their dates in different ways, which the balances don't show.
    private(set) var isSeveral = false

    private enum Direction {
        case out, into
    }

    init(_ lines: [String], today: Day) throws {
        let dates = StatementDates(lines, today: today)
        var parts: [String: Int] = [:]
        var part = 0
        var day: Day?
        // A line that opens with a date starts a new one, so whatever comes before the next date goes with it.
        var blocks: [Block] = []
        // Nothing else belongs to the last one after a heading, a balance or a gap.
        var isOpen = false
        // Words after that, with nothing to say what they are about.
        var isLoose = false
        for line in lines {
            try Task.checkCancellation()
            let isWaiting = isOpen && blocks.last.map { $0.isDated && $0.rows.isEmpty } ?? false
            guard line.isEmpty == false else {
                if isWaiting == false { (isOpen, isLoose) = (false, false) }
                continue
            }
            // "Oct 21 Card purchase", and then "7-11 STORE 20.00"
            let opening = isWaiting && dates.isUsual(line) == false ? nil : dates.opening(line[...])
            // The day it was posted often comes second.
            let rest = opening.map { dates.opening($0.rest)?.rest ?? $0.rest } ?? line[...]
            let isExchange = rest.contains(Self.exchange)
            let amounts = Figure.all(in: rest).filter { isExchange == false || $0.label.contains(Self.rate) == false }
            if sumUp(amounts, isDated: opening != nil) || rest.contains(Self.due) {
                if isWaiting == false { (isOpen, isLoose) = (false, false) }
                continue
            }
            if opening == nil, let heading = Self.heading(line) {
                part = parts[heading, default: parts.count + 1]
                parts[heading] = part
            }
            // Amounts at the end belong together. One in the middle has something else after it.
            let ending = Figure.trailing(amounts, in: rest)
            // "11.99 X 1.088407006 (EXCHG RATE)" is about the one above it.
            guard let foremost = amounts.first, isExchange == false || ending.isEmpty == false && (opening != nil || isWaiting) else {
                if let opening {
                    guard rest.contains(Self.range) == false, dates.isUsual(line) else { isOpen = false; continue }
                    let words = isExchange ? amounts.first?.before.trimmingCharacters(in: .whitespaces) ?? "" : String(rest)
                    blocks.append(Block(isDated: true, follows: isOpen, isLoose: isLoose, gaps: [words.contains(where: \.isLetter) ? [words] : []]))
                    (day, isOpen, isLoose) = (opening.day, true, false)
                } else if Self.isPlain(line) {
                    if isWaiting == false { (isOpen, isLoose) = (false, false) }
                } else if isExchange == false, line.utf8.count < 100, line.contains(where: \.isLetter) {
                    if isOpen, let last = blocks.indices.last {
                        if blocks[last].gaps[blocks[last].rows.count].count < 3 { blocks[last].gaps[blocks[last].rows.count].append(line) } else if isWaiting { (day, isOpen) = (nil, false) }
                    } else { isLoose = true }
                }
                continue
            }
            var figures = (ending.isEmpty ? [foremost] : ending).map(\.figure)
            var text = (isExchange ? foremost : ending.first ?? foremost).before.trimmingCharacters(in: .whitespaces)
            if opening != nil, let name = Self.name(after: foremost, before: ending, in: rest), dates.looksDated(name) == false {
                (text, figures) = (name, [foremost.figure] + ending.map(\.figure))
            }
            let isDated = opening != nil || isWaiting
            // One with a date that can't be read isn't from the same day as the line above it.
            let isLost = isDated == false && dates.looksDated(line)
            day = opening?.day ?? (isLost ? nil : day)
            let hasWords = isOpen && opening == nil && isLost == false && blocks.last?.gaps.last?.isEmpty == false
            // "Dec 28 884.51 Jan 2 2,884.51" is what was left on each day.
            guard text.isEmpty == false || hasWords, text.prefixMatch(of: Self.amount) == nil, isDated || isLost || day != nil && (hasWords || text.contains(where: \.isLetter)) else {
                isOpen = false
                continue
            }
            if opening != nil || isLost || isOpen == false {
                blocks.append(Block(isDated: isDated, follows: isOpen, isLoose: isLoose && isLost == false, gaps: [[]]))
            }
            (isOpen, isLoose) = (true, false)
            blocks[blocks.count - 1].rows.append(rows.count)
            blocks[blocks.count - 1].gaps.append([])
            items.append(.row(rows.count))
            let columns = figures.dropLast()
            rows.append(Row(day: day, isDated: isDated, text: text, figures: (columns.contains { $0.cents != 0 } ? columns.filter { $0.cents != 0 } : columns.prefix(1)) + figures.suffix(1), part: part))
        }
        name(blocks)
        // With two statements in one file, it can't tell which one is the card's.
        isCard = first.count < 2 && Self.isCard(lines)
        isSeveral = first.count > 1 && dates.isSpread
    }

    /// Keeps the balances and totals on a line. `true` when it had a balance, so it's nothing else.
    private mutating func sumUp(_ amounts: [Figure.Placed], isDated: Bool) -> Bool {
        var hasBalance = false
        for amount in amounts {
            if let isFirst = Self.balance(amount.label) {
                hasBalance = true
                items.append(.balance(amount.figure.balance, isFirst: isFirst, isCarried: amount.label.localizedCaseInsensitiveContains("forward")))
                if isFirst { first.insert(amount.figure.balance) } else { last.insert(amount.figure.balance) }
                let isCarried = amount.label.localizedCaseInsensitiveContains("forward")
                if isFirst, isCarried == false || opened == nil {
                    // Totals between one account and the next can be about either.
                    if let closedAt { for index in totals.indices.dropFirst(closedAt) { totals[index].opening = nil } }
                    (opened, openedAt, closedAt) = (amount.figure.balance, rows.count, nil)
                } else if isFirst == false, isCarried == false, rows.count > openedAt { closedAt = totals.count }
            } else if isDated == false, amount.figure.cents > 0 {
                if let direction = Self.direction(amount.label) { totals.append((direction, amount.figure.cents, opened)) }
                if amount.label.contains(Self.interest) { interest.insert(amount.figure.cents) } else if amount.label.contains(Self.fee) { fees.insert(amount.figure.cents) }
            }
        }
        return hasBalance
    }

    /// "15.49 NETFLIX.COM", when a line starts with the amount.
    private static func name(after amount: Figure.Placed, before ending: [Figure.Placed], in text: Substring) -> String? {
        guard amount.before.allSatisfy(\.isWhitespace) else { return nil }
        let end = ending.first?.before.endIndex ?? text.endIndex
        guard amount.end < end else { return nil }
        let name = text[amount.end..<end].trimmingCharacters(in: .whitespaces)
        return name.contains(where: \.isLetter) ? name : nil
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
    nonisolated(unsafe) private static let exchange = /(?i)\bexch(g|ange) rate\b/
    /// "at exchange rate 12.35"
    nonisolated(unsafe) private static let rate = /(?i)\bexch(g|ange) rate( of| is|:)?\s*$/
    nonisolated(unsafe) private static let range = /^([-–—]|to\b|through\b)/
    nonisolated(unsafe) private static let amount = /[$€£]?[\d,]+\.\d{2}(\s|$)/

    /// Whether the words by an amount call it the balance at the start, or the one at the end.
    private static func balance(_ label: Substring) -> Bool? {
        guard label.localizedCaseInsensitiveContains("balance") || label.localizedCaseInsensitiveContains("forward") else { return nil }
        if let match = label.matches(of: opens).last, label[match.range.upperBound...].contains(when) { return true }
        if let match = label.matches(of: closes).last, label[match.range.upperBound...].contains(when) { return false }
        return nil
    }

    nonisolated(unsafe) private static let inside = /(total )?(money|paid|payments) in/
    nonisolated(unsafe) private static let outside = /(total )?(money|paid|payments) out/
    private static let intoWords: Set<Substring> = ["deposits", "additions", "credits"]
    private static let outWords: Set<Substring> = ["withdrawals", "purchases", "subtractions", "deductions", "debits", "charges", "checks", "cheques"]
    private static let plainWords: Set<Substring> = ["total", "totals", "new", "other", "all", "and", "of", "your", "from", "into", "to", "this", "period", "account", "payments", "electronic", "atm", "debit", "card"]
    private static let headings: Set<Substring> = intoWords.union(outWords).union(["payments", "fees", "interest", "transactions", "activity", "advances", "transfers", "adjustments", "balances"])

    private static func words(_ text: some StringProtocol) -> [Substring] { text.lowercased().split { $0.isLetter == false }.map { $0 } }

    /// "Deposits and other additions" came in and "Purchases" went out. Only when every word is
    /// understood, since fees can be refunded and deposits returned.
    private static func direction(_ label: Substring) -> Direction? {
        let words = words(label), plain = words.joined(separator: " ")
        if plain.wholeMatch(of: inside) != nil { return .into }
        if plain.wholeMatch(of: outside) != nil { return .out }
        guard words.allSatisfy({ intoWords.contains($0) || outWords.contains($0) || plainWords.contains($0) }) else { return nil }
        let (isInto, isOut) = (words.contains(where: intoWords.contains), words.contains(where: outWords.contains))
        return isInto == isOut ? nil : isInto ? .into : .out
    }

    /// A date, the amounts up to the next date, and the words before, between and after them.
    private struct Block {
        let isDated: Bool
        /// Directly after the one before it.
        let follows: Bool
        /// Words came before it that may have been its name.
        var isLoose = false
        var rows: [Int] = []
        var gaps: [[String]]
    }

    /// Gives every line its words. With one amount to a date they can only be about that one.
    /// With more, it takes a statement that always prints the amount first, or always last.
    private mutating func name(_ blocks: [Block]) {
        var blocks = blocks
        let isLast = blocks.contains { $0.rows.isEmpty == false && $0.gaps[0].isEmpty == false }
        // A date with words and no amount is about the one above it.
        // Where the amount comes last, it's one whose amount is missing.
        for index in blocks.indices.dropFirst() where isLast == false && blocks[index].rows.isEmpty && blocks[index].follows {
            guard let above = blocks[..<index].lastIndex(where: { $0.rows.isEmpty == false }), blocks[(above + 1)...index].allSatisfy(\.follows) else { continue }
            blocks[above].gaps[blocks[above].rows.count] += blocks[index].gaps[0]
        }
        let isFirst = zip(blocks, blocks.dropFirst()).contains { $1.follows && $1.isDated && $0.rows.isEmpty == false && $0.gaps[$0.rows.count].isEmpty == false }
        for (index, block) in blocks.enumerated() where block.rows.isEmpty == false {
            // The words above it can be on the page before.
            let isCut = block.isDated == false && isLast && (block.isLoose || index > 0 && blocks[index - 1].gaps.last?.isEmpty == false)
            for (place, row) in block.rows.enumerated() {
                var before = place == 0 ? block.gaps[0] : [], after = place == block.rows.count - 1 ? block.gaps[place + 1] : []
                if place > 0, block.gaps[place].isEmpty == false {
                    if isLast, isFirst == false { before = block.gaps[place] } else if isLast == isFirst { rows[row].isNamed = false }
                }
                if place < block.rows.count - 1, block.gaps[place + 1].isEmpty == false {
                    if isFirst, isLast == false { after = block.gaps[place + 1] } else if isLast == isFirst { rows[row].isNamed = false }
                }
                if place == 0, isCut { rows[row].isNamed = false }
                if isLast, isFirst == false { after = [] }
                rows[row].text = (before + [rows[row].text]).joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if Self.isAnnouncement(rows[row].text) {
                    // "Point of sale purchase", and the name below it.
                    if let name = after.first { (rows[row].text, after[0], rows[row].isAnnounced) = (name, rows[row].text, true) } else { rows[row].isNamed = false }
                }
                rows[row].memo = after.joined(separator: " ")
            }
        }
        // Names that stand above their line look like they are below the one before. Then the last one has none.
        var start = 0
        for end in 1...max(1, blocks.count) where end >= blocks.count || blocks[end].follows == false {
            let announced = blocks[start..<min(end, blocks.count)].flatMap(\.rows).filter { rows[$0].isAnnounced || Self.isAnnouncement(rows[$0].text) }
            if start < blocks.count, blocks[start].isLoose, announced.contains(where: { rows[$0].isAnnounced == false }) { for row in announced { rows[row].isNamed = false } }
            start = end
        }
    }

    private static let announcing: Set<Substring> = [
        "point", "of", "sale", "pos", "purchase", "debit", "retail", "visa", "mastercard", "interac", "contactless", "card", "preauthorized",
        "pre", "authorized", "recurring", "payment", "online", "banking", "internet", "bill", "pay", "direct", "checkcard"
    ]

    /// Says how it was paid, and not to whom.
    private static func isAnnouncement(_ text: String) -> Bool {
        let words = words(text)
        return words.allSatisfy(announcing.contains) && words.contains { ["purchase", "sale", "debit", "pay"].contains($0) }
    }

    nonisolated(unsafe) private static let footer = /(?i)(continued (on|over|next)|page \d)\b/
    private static let columns: Set<Substring> = ["date", "description", "details", "detail", "type", "amount", "balance", "daily", "ending", "posting", "posted", "trans", "transaction", "purchase", "reference", "number", "in", "out", "paid", "money", "page", "service", "cash", "summary", "or"]

    /// A heading, going by every word in it, or the bottom of a page.
    private static func isPlain(_ line: String) -> Bool {
        if line.prefixMatch(of: footer) != nil { return true }
        let words = words(line).filter { $0 != "continued" }
        return words.isEmpty == false && words.allSatisfy { headings.contains($0) || plainWords.contains($0) || columns.contains($0) }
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
    /// about either side of it. `nil` when nothing does, or two things disagree. `balances` are
    /// the ones this account went through, when there are others in the file.
    func isOwed(_ steps: [(row: Int, step: PrintedSum.Step)], through balances: Set<Int>?) -> Bool? {
        // With others, it can't tell which one is the card.
        let isCard = isCard && balances == nil
        var votes: Set<Bool> = isCard ? [true] : []
        // A printed total that one side adds up to, altogether or in one part.
        let (up, down) = (sums(steps.filter { $0.step.change > 0 }), sums(steps.filter { $0.step.change < 0 }))
        for total in totals(through: balances) {
            if up.contains(total.cents), down.contains(total.cents) == false { votes.insert(total.direction == .out) }
            if down.contains(total.cents), up.contains(total.cents) == false { votes.insert(total.direction == .into) }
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

    /// One from another account says nothing about this one.
    private func totals(through balances: Set<Int>?) -> [(direction: Direction, cents: Int, opening: Int?)] {
        guard let balances else { return totals }
        return totals.filter { $0.opening.map(balances.contains) == true }
    }

    /// Whether the statement prints a total that these rows don't add up to, so there were more.
    func isShort(_ steps: [(row: Int, step: PrintedSum.Step)], isOwed: Bool, through balances: Set<Int>?) -> Bool {
        let up = steps.reduce(0) { $0 + max(0, $1.step.change) }, down = steps.reduce(0) { $0 - min(0, $1.step.change) }
        return totals(through: balances).contains { (($0.direction == .out) == isOwed ? up : down) < $0.cents }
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
        let words = memo.isEmpty || isAnnounced == false ? text : text + " " + memo
        guard words.contains(Self.back) == false else { return nil }
        if let match = words.firstMatch(of: Self.into) { return (match.1.lowercased(), false) }
        if let match = words.firstMatch(of: Self.out) { return (match.1.lowercased(), true) }
        guard let service = ServiceCatalog.standard.service(matching: Descriptor(text)), [.subscription, .bill, .usage].contains(service.kind) else { return nil }
        return (service.id, true)
    }
}
