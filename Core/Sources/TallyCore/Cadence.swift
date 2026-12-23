import Foundation

public enum Cadence: String, CaseIterable, Sendable, Codable {
    case weekly, biweekly, fourWeeks, monthly, bimonthly, quarterly, semiannual, annual

    public var months: Int? {
        switch self {
        case .weekly, .biweekly, .fourWeeks: nil
        case .monthly: 1
        case .bimonthly: 2
        case .quarterly: 3
        case .semiannual: 6
        case .annual: 12
        }
    }

    public var approximateDays: Int {
        switch self {
        case .weekly: 7
        case .biweekly: 14
        case .fourWeeks: 28
        case .monthly: 30
        case .bimonthly: 61
        case .quarterly: 91
        case .semiannual: 182
        case .annual: 365
        }
    }

    /// How far a charge may drift from its due day: weekends, posting delays
    /// and short months.
    var tolerance: Int {
        switch self {
        case .weekly, .fourWeeks: 1
        case .biweekly: 2
        case .monthly: 4
        case .bimonthly, .quarterly: 6
        case .semiannual: 9
        case .annual: 14
        }
    }

    /// Periods that may be missing from one gap (a paused month, a statement
    /// the person never imported) before the pattern stops being one pattern.
    var allowedSkips: Int {
        switch self {
        case .weekly, .biweekly, .fourWeeks, .monthly: 2
        case .bimonthly, .quarterly, .semiannual, .annual: 0
        }
    }

    /// Schedules common enough that two matching charges mean something.
    var isCommon: Bool { self == .monthly || self == .annual || self == .quarterly || self == .semiannual }

    public func next(after day: Day, count: Int = 1, anchor: Int? = nil) -> Day {
        if let months {
            return day.adding(months: months * count, anchor: anchor)
        }
        return day.adding(days: approximateDays * count)
    }

    /// The first due day on or after `today`, keeping the billing day.
    public func upcoming(after last: Day, onOrAfter today: Day, anchor: Int? = nil) -> Day {
        // Longest possible period, so the estimate always starts early.
        let longest = months.map { $0 * 31 } ?? approximateDays
        var count = max(1, (today - last) / longest)
        while next(after: last, count: count, anchor: anchor) < today { count += 1 }
        return next(after: last, count: count, anchor: anchor)
    }

    public func monthlyAmount(of amount: Decimal) -> Decimal {
        switch self {
        case .weekly: amount * 52 / 12
        case .biweekly: amount * 26 / 12
        case .fourWeeks: amount * 13 / 12
        case .monthly: amount
        case .bimonthly: amount / 2
        case .quarterly: amount / 3
        case .semiannual: amount / 6
        case .annual: amount / 12
        }
    }

    public func yearlyAmount(of amount: Decimal) -> Decimal {
        monthlyAmount(of: amount) * 12
    }

    static func nearest(toDays days: Int) -> Cadence? {
        // Calendar months run 28 to 31 days, so 28 alone doesn't mean four weeks.
        if (27...33).contains(days) { return .monthly }
        return allCases.first { abs($0.approximateDays - days) <= $0.tolerance + 1 }
    }
}
