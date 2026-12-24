import Foundation

/// One repeating run of charges from a single business.
struct Pattern {
    let charges: [Charge]
    let cadence: Cadence
    /// Day of the month the plan bills on, when it bills by month.
    let anchor: Int?
    /// Share of this business's comparable charges that the run explains.
    let purity: Double
    /// 0…1, how closely charges land on their due days.
    let regularity: Double
    let skipped: Int

    var last: Charge { charges[charges.count - 1] }

    /// Spread of prices, ignoring a step to a new steady price.
    var priceVariation: Double {
        let values = charges.map(\.value)
        guard values.count > 1 else { return 0 }
        let steady = zip(values, values.dropFirst()).filter { abs($0 - $1) <= max(0.02, $0 * 0.03) }.count
        return 1 - Double(steady) / Double(values.count - 1)
    }
}

/// Finds billing schedules in one business's charges.
///
/// Three questions, in order: does everything here follow one schedule? If not,
/// do charges of one price follow a schedule? And do two of those runs meet end
/// to end, which means the price changed rather than a second plan started?
enum PatternFinder {
    /// Nobody holds this many plans with a business Tally has never heard of.
    /// A shop visited often enough lines up with some schedule by chance.
    private static let mostUnknownPlans = 3
    /// More than one household has with any one company.
    private static let mostPlans = 12

    /// `isKnownPlan` says every charge here is from a subscription service. Then
    /// a price can jump freely between bills, since that is just a plan change,
    /// and several plans are told apart by the day they bill. `isBill` says it is
    /// a household biller, where one family can hold any number of policies.
    static func patterns(in charges: [Charge], isKnownPlan: Bool = false, isBill: Bool = false) -> [Pattern] {
        let sorted = charges.sorted { $0.day == $1.day ? $0.id < $1.id : $0.day < $1.day }
        guard sorted.count >= 2 else { return [] }

        let known = Cadence.allCases.filter(\.isCommon)
        if isTooFrequent(sorted) == false, let whole = bestRun(in: sorted), whole.purity >= 0.8, isKnownPlan || isCoherent(whole) {
            guard isKnownPlan || isBill else { return [whole] }
            // The odd ones out may be a second plan, or the same one resumed.
            let used = Set(whole.charges.map(\.id))
            let others = extractRuns(from: sorted.filter { used.contains($0.id) == false }, maxDrift: 2, cadences: known).runs
            return [whole] + others.filter { $0.charges.count >= 3 }
        }

        let byPrice = runsByPrice(sorted, skipsFrequent: isKnownPlan == false && isBill == false)
        guard isKnownPlan else { return byPrice.count > mostUnknownPlans && isBill == false ? [] : byPrice }
        let byDay = extractRuns(from: sorted, maxDrift: 2, cadences: known).runs
        let covered = { (runs: [Pattern]) in runs.reduce(0) { $0 + $1.charges.count } }
        return covered(byDay) >= covered(byPrice) ? byDay : byPrice
    }

    /// Charged more often than any schedule explains, like a lunch spot. Trying
    /// every schedule on a few thousand of these takes seconds.
    private static func isTooFrequent(_ charges: [Charge]) -> Bool {
        charges.count >= 40 && charges.count * 5 > charges[charges.count - 1].day - charges[0].day
    }

    private static func extractRuns(from charges: [Charge], maxDrift: Int = .max, cadences: [Cadence] = Cadence.allCases) -> (runs: [Pattern], leftover: [Charge]) {
        var remaining = charges
        var runs: [Pattern] = []
        while runs.count < mostPlans, let run = bestRun(in: remaining, maxDrift: maxDrift, cadences: cadences) {
            runs.append(run)
            let used = Set(run.charges.map(\.id))
            remaining.removeAll { used.contains($0.id) }
        }
        return (runs, remaining)
    }

    private static func runsByPrice(_ sorted: [Charge], skipsFrequent: Bool) -> [Pattern] {
        var runs: [Pattern] = []
        var leftover: [Charge] = []
        for cluster in priceClusters(sorted) {
            if skipsFrequent, isTooFrequent(cluster) { continue }
            let (found, remaining) = extractRuns(from: cluster)
            // Two seats billed on different days are two runs, and together they
            // explain the cluster. A latte that happens to line up does not.
            let explained = Double(found.reduce(0) { $0 + $1.charges.count }) / Double(cluster.count)
            if explained >= 0.7 {
                runs += found
                leftover += remaining
            } else {
                leftover += cluster
            }
        }
        return joinPriceSteps(runs, leftover: leftover)
    }

    /// A single schedule may carry changing amounts (a metered bill) but two
    /// unrelated purchases a month apart are not one.
    private static func isCoherent(_ run: Pattern) -> Bool {
        if run.charges.count == 2 {
            let (first, second) = (run.charges[0].value, run.charges[1].value)
            return abs(first - second) <= max(first, second) * 0.15
        }
        return true
    }

    // MARK: Runs

    private static func bestRun(in charges: [Charge], maxDrift: Int = .max, cadences: [Cadence] = Cadence.allCases) -> Pattern? {
        guard charges.count >= 2 else { return nil }
        var best: (score: Double, pattern: Pattern)?
        for cadence in cadences {
            // Later starts only matter while they could still beat the best run.
            for start in charges.indices.dropLast() {
                if let best, Double(charges.count - start) <= best.score { break }
                guard let candidate = run(from: start, in: charges, cadence: cadence, maxDrift: maxDrift) else { continue }
                if candidate.score > (best?.score ?? 0) { best = candidate }
            }
        }
        return best?.pattern
    }

    private static func run(from start: Int, in charges: [Charge], cadence: Cadence, maxDrift: Int) -> (score: Double, pattern: Pattern)? {
        var picked = [charges[start]]
        var index = start
        var deviation = 0.0
        var skipped = 0
        let tolerance = min(cadence.tolerance, maxDrift)
        let anchor = cadence.months == nil ? nil : charges[start...].prefix(6).map(\.day.components.day).max()

        while true {
            var match: (index: Int, distance: Int, skips: Int)?
            for skips in 0...cadence.allowedSkips {
                let due = cadence.next(after: picked[picked.count - 1].day, count: skips + 1, anchor: nil)
                for next in (index + 1)..<max(index + 1, charges.count) {
                    let distance = abs(charges[next].day - due)
                    if charges[next].day - due > tolerance { break }
                    guard distance <= tolerance else { continue }
                    let previous = picked[picked.count - 1].value
                    let cost = distance * 4 + (abs(charges[next].value - previous) <= previous * 0.03 ? 0 : 3)
                    let current = match.map {
                        $0.distance * 4 + (abs(charges[$0.index].value - previous) <= previous * 0.03 ? 0 : 3)
                    }
                    if current == nil || cost < current! { match = (next, distance, skips) }
                }
                if match != nil { break }
            }
            guard let match else { break }
            deviation += Double(match.distance) / Double(cadence.tolerance + 1)
            skipped += match.skips
            index = match.index
            picked.append(charges[index])
        }

        // Any two charges are some number of weeks apart. Only the schedules
        // people actually get billed on count from just two.
        guard picked.count >= (cadence.isCommon ? 2 : 3) else { return nil }
        // A gap in the middle needs a run on both sides to be believable.
        guard skipped == 0 || picked.count >= 3 + skipped else { return nil }
        let window = charges.filter { $0.day >= picked[0].day && $0.day <= picked[picked.count - 1].day }
        let regularity = 1 - deviation / Double(picked.count - 1)
        let billingDay = anchor.map { _ in billingAnchor(of: picked) }
        let pattern = Pattern(
            charges: picked,
            cadence: cadence,
            anchor: billingDay,
            purity: Double(picked.count) / Double(max(window.count, charges.count)),
            regularity: regularity,
            skipped: skipped
        )
        return (Double(picked.count) - Double(skipped) * 0.7 - (1 - regularity) * 0.9, pattern)
    }

    /// Month-end plans show up as 28, 30 and 31, so the latest day wins unless
    /// charges cluster on an ordinary date.
    private static func billingAnchor(of charges: [Charge]) -> Int {
        let days = charges.map(\.day.components.day)
        if days.allSatisfy({ $0 >= 28 }) { return days.max() ?? 1 }
        let counts = Dictionary(days.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }?.key ?? days[days.count - 1]
    }

    // MARK: Prices

    /// Groups charges within 3% of each other: tax and exchange-rate drift.
    private static func priceClusters(_ charges: [Charge]) -> [[Charge]] {
        var clusters: [[Charge]] = []
        for charge in charges.sorted(by: { $0.value < $1.value }) {
            if let first = clusters.last?.first, charge.value - first.value <= max(0.02, first.value * 0.03) {
                clusters[clusters.count - 1].append(charge)
            } else {
                clusters.append([charge])
            }
        }
        return clusters.map { $0.sorted { $0.day < $1.day } }
    }

    private static func joinPriceSteps(_ runs: [Pattern], leftover: [Charge]) -> [Pattern] {
        var pending = runs.sorted { $0.charges[0].day < $1.charges[0].day }
        var singles = leftover.sorted { $0.day < $1.day }
        var result: [Pattern] = []
        while pending.isEmpty == false {
            var current = pending.removeFirst()
            while true {
                let due = current.cadence.next(after: current.last.day)
                let price = current.last.value
                let near = { (charge: Charge) in
                    abs(charge.day - due) <= current.cadence.tolerance
                        && charge.value <= price * 1.8 && charge.value >= price * 0.55
                }
                if let index = pending.firstIndex(where: { $0.cadence == current.cadence && near($0.charges[0]) }) {
                    current = merge(current, pending.remove(at: index).charges)
                } else if let index = singles.firstIndex(where: near) {
                    current = merge(current, [singles.remove(at: index)])
                } else {
                    break
                }
            }
            result.append(current)
        }
        return result
    }

    private static func merge(_ run: Pattern, _ more: [Charge]) -> Pattern {
        Pattern(
            charges: run.charges + more,
            cadence: run.cadence,
            anchor: run.cadence.months == nil ? nil : billingAnchor(of: run.charges + more),
            purity: run.purity,
            regularity: run.regularity,
            skipped: run.skipped
        )
    }
}
