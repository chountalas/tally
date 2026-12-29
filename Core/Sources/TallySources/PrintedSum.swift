import Foundation

/// How the lines of a statement lead from one balance to the next.
struct PrintedSum {
    struct Step {
        /// What it did to the balance, in cents.
        let change: Int
        /// Which of the amounts on the line that is.
        let figure: Int
        /// Counts the accounts, since a file can hold more than one.
        let run: Int
    }

    fileprivate(set) var steps: [Int: Step] = [:]
    /// The ones each account went through, by its `run`. Empty when there's only one account.
    fileprivate(set) var balances: [Int: Set<Int>] = [:]
    /// Parts the balances do without, such as a list of what comes back every month.
    fileprivate(set) var spare: Set<Int> = []
    fileprivate(set) var isWhole = false
}

extension PrintedPage {
    /// How the balances account for the lines, as far as they do.
    var followed: PrintedSum {
        guard rows.contains(where: { $0.figures.count > 1 }) else { return addUp() }
        let each = followBalances()
        if each.steps.count * 2 > rows.count(where: \.isDated) { return each }
        let all = addUp()
        return all.steps.isEmpty ? each : all
    }

    // MARK: A balance on every line, or for every day

    private func followBalances() -> PrintedSum {
        let days = rows.filter(\.isDated).compactMap(\.day)
        let rises = zip(days, days.dropFirst()).count { $0 < $1 }, falls = zip(days, days.dropFirst()).count { $0 > $1 }
        // Some list the newest first. The dates say so, or else what adds up.
        let down = follow(items), up = follow(items.reversed())
        if rises != falls { return rises > falls ? down : up }
        if down.steps.count != up.steps.count { return down.steps.count > up.steps.count ? down : up }
        return down.steps.mapValues(\.change) == up.steps.mapValues(\.change) ? down : PrintedSum()
    }

    private func follow(_ items: [Item]) -> PrintedSum {
        var sum = PrintedSum()
        var known: Int?, seen: Set<Int> = [], used: Set<Int> = [], run = 0, work = 0
        var group: [Int] = []
        // What each account started with, and where one ended on the balance the next one started with.
        var starts: [Int: Int] = [:], meetings: Set<Int> = [], isClosed = false

        /// Takes the lines since the last balance to this one, when there is only one way to.
        func reach(_ balance: Int) -> Bool {
            guard group.isEmpty == false, let (start, signs) = solve(group, from: first.subtracting(used).union(known.map { [$0] } ?? []), to: balance, work: &work) else { return false }
            // Another account starts from a balance of its own.
            if start != known {
                run += 1
                used.insert(start)
            }
            starts[run] = starts[run] ?? start
            for (row, sign) in zip(group, signs) where sign != 0 {
                let place = max(0, rows[row].figures.count - 2), figure = rows[row].figures[place]
                // A mark that says otherwise means something was misread.
                if figure.says.map({ $0 == (sign > 0) }) ?? true { sum.steps[row] = PrintedSum.Step(change: sign * figure.cents, figure: place, run: run) }
            }
            (known, group) = (balance, [])
            seen.formUnion([start, balance])
            sum.balances[run, default: []].formUnion([start, balance])
            return true
        }

        for item in items {
            switch item {
            case let .balance(balance, isFirst, isCarried):
                // Lines without a date before it are the summary, which adds up too.
                if group.allSatisfy({ rows[$0].isDated == false }) { group = [] }
                let isReached = reach(balance)
                if isReached == false, isFirst, group.isEmpty, known == balance, sum.balances[run] != nil, isClosed || isCarried == false {
                    // Another account that starts with what this one ended with. A balance carried to the next page isn't.
                    run += 1
                    meetings.insert(balance)
                    used.insert(balance)
                } else if isReached == false, isFirst, used.contains(balance) == false {
                    // The one at the top can be on every page.
                    if known != balance { run += 1 }
                    (known, group) = (balance, [])
                    (seen, used) = (seen.union([balance]), used.union([balance]))
                }
                isClosed = isFirst == false && isCarried == false && known == balance
            case let .row(row):
                isClosed = false
                group.append(row)
                guard rows[row].figures.count > 1, let balance = rows[row].figures.last?.balance, reach(balance) == false else { continue }
                if rows[row].isDated { (known, group) = (balance, []) } else { group.removeLast() }
            }
        }
        sum.isWhole = known.map(last.contains) == true && last.isSubset(of: seen)
        // A balance where two of them meet belongs to the one that starts there, unless both do.
        for meeting in meetings {
            let starting = starts.filter { $0.value == meeting }.map(\.key)
            for run in sum.balances.keys where starting != [run] { sum.balances[run]?.remove(meeting) }
        }
        if first.count < 2, meetings.isEmpty { sum.balances = [:] }
        return sum
    }

    /// Finds the one way these amounts lead from a balance to the next. Banks that print it once
    /// a day leave a few to add up. A line without a date may be about anything, so it can stay out.
    private func solve(_ group: [Int], from starts: Set<Int>, to end: Int, work: inout Int) -> (start: Int, signs: [Int])? {
        guard group.allSatisfy({ rows[$0].figures.count <= 2 }) else { return nil }
        let amounts = group.map { rows[$0].figures[max(0, rows[$0].figures.count - 2)].cents }
        return Self.solve(amounts.enumerated().map { place, cents in cents == 0 ? [0] : rows[group[place]].isDated ? [cents, -cents] : [cents, -cents, 0] }, work: &work) { sum in
            starts.contains(end - sum) ? end - sum : nil
        }.map { found in (found.start, zip(found.changes, amounts).map { $0 == 0 ? 0 : $0 == $1 ? 1 : -1 }) }
    }

    // MARK: Only the first balance and the last

    /// Without a balance on the lines, all of them together lead from the first to the last. A
    /// part is all money in or all money out, except for lines with the other sign.
    private func addUp() -> PrintedSum {
        var sum = PrintedSum()
        let parts = Dictionary(grouping: rows.indices.filter { rows[$0].isDated }) { rows[$0].part }.sorted { $0.key < $1.key }
        guard parts.isEmpty == false, parts.count <= 5 else { return sum }
        let sums = parts.map { $0.value.reduce(0) { $0 + (rows[$1].figures.last?.signed ?? 0) } }
        // Interest doesn't always come with a date.
        var undated: Set<Int> = [0]
        for one in interest.sorted().prefix(6) { undated.formUnion(undated.map { $0 + one }) }
        let others = fees.union(rows.filter { $0.isDated == false && $0.text.contains(Self.date) }.compactMap { $0.figures.last?.cents }).subtracting(undated)
        var work = 0
        // Everything first, then without one line that can't be read, or a part that only repeats another.
        for (rest, canSpare) in [([0], false), (undated, false), (others, false), (undated, true)] as [(Set<Int>, Bool)] {
            guard first.count * last.count * rest.count <= Self.mostEnds else { continue }
            let ends = Set(first.flatMap { first in last.flatMap { last in rest.flatMap { [last - first - $0, last - first + $0] } } })
            let choices = sums.map { $0 == 0 ? [0] : canSpare ? [$0, -$0, 0] : [$0, -$0] }
            guard let found = Self.solve(choices, work: &work, start: { ends.contains($0) ? 0 : nil }), found.changes.contains(where: { $0 != 0 }) else { continue }
            // A minus is for what makes the balance smaller, so they can't all be the other way round.
            if found.changes == sums.map({ -$0 }), parts.contains(where: { $0.value.contains { rows[$0].figures.last?.mark == .minus } }) { continue }
            for (place, part) in parts.enumerated() {
                guard found.changes[place] != 0 else { sum.spare.insert(part.key); continue }
                let sign = found.changes[place] == sums[place] ? 1 : -1
                let figures = part.value.compactMap { rows[$0].figures.last }.filter { $0.cents > 0 }
                // The other way round, a minus is for what went back. That can't be all of them.
                if sign < 0, figures.allSatisfy({ $0.mark == .minus }) { continue }
                for row in part.value {
                    // And a plus never made it smaller.
                    guard let figure = rows[row].figures.last, figure.cents > 0, sign > 0 || figure.mark != .plus else { continue }
                    sum.steps[row] = PrintedSum.Step(change: sign * figure.signed, figure: rows[row].figures.count - 1, run: 0)
                }
            }
            sum.isWhole = first.count == 1 && last.count == 1 && canSpare == false && rest != others
            return sum
        }
        return sum
    }

    /// Behind a word that was printed in the margin.
    nonisolated(unsafe) private static let date = /\d[\/.-]\d|[A-Z][a-z]{2} \d/

    // MARK: Trying

    /// More than this for one statement takes too long.
    private static let mostWork = 3_000_000
    private static let mostWays = 512
    private static let mostEnds = 100_000

    /// Picks one of each, so that together they fit. `nil` unless there is exactly one way.
    private static func solve(_ choices: [[Int]], work: inout Int, start: (Int) -> Int?) -> (start: Int, changes: [Int])? {
        var ways = 1
        for choice in choices {
            ways *= choice.count
            // With too many, one of them fits by chance.
            if ways > mostWays { return nil }
        }
        work += ways * choices.count
        guard work < mostWork else { return nil }
        var found: (start: Int, changes: [Int])?
        for way in 0..<ways {
            var rest = way
            let changes = choices.map { choice in
                defer { rest /= choice.count }
                return choice[rest % choice.count]
            }
            guard let start = start(changes.reduce(0, +)) else { continue }
            if found != nil { return nil }
            found = (start, changes)
        }
        return found
    }
}
