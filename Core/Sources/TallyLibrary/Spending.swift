import Foundation
import TallyCore

/// Totals and dates for the screens.
public extension Library {
    struct Due: Identifiable, Sendable, Equatable {
        public var id: String { "\(plan.id)-\(day.number)" }
        public let plan: Plan
        public let day: Day
    }

    struct Payment: Identifiable, Sendable, Equatable {
        public let id: String
        public let plan: Plan
        public let day: Day
        public let amount: Decimal
    }

    struct Month: Identifiable, Sendable, Equatable {
        public var id: Int { start.number }
        public let start: Day
        public let total: Decimal
    }

    struct Share: Identifiable, Sendable, Equatable {
        public var id: String { category }
        public let category: String
        public let monthly: Decimal
        /// The subscriptions in it, dearest first.
        public let names: [String]
    }

    func questions(on today: Day) -> [Plan] {
        plans.filter { $0.isQuestion(on: today) }.sorted { ($0.detection?.confidence ?? 0) > ($1.detection?.confidence ?? 0) }
    }

    /// The currency most of the list is in. Tally never guesses exchange rates.
    var mainCurrency: String {
        let counts = Dictionary(plans.filter(\.isListed).map { ($0.currency, 1) }, uniquingKeysWith: +)
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? Locale.current.currency?.identifier ?? "USD"
    }

    /// What running plans cost per month, by currency.
    func monthlyTotals(bills: Bool, on today: Day) -> [String: Decimal] {
        Dictionary(plans.filter { $0.isRunning(on: today) && $0.isBill == bills }.map { ($0.currency, $0.monthlyAmount) }, uniquingKeysWith: +)
    }

    /// Charges expected between two days, soonest first.
    func due(from start: Day, through end: Day, today: Day) -> [Due] {
        plans.filter { $0.isListed && [.active, .trial].contains($0.status(on: today)) }.flatMap { plan -> [Due] in
            guard var day = plan.nextDay(on: today) else { return [] }
            var result: [Due] = []
            while day <= end {
                if day >= start { result.append(Due(plan: plan, day: day)) }
                day = plan.cadence.next(after: day, anchor: plan.billingDay)
            }
            return result
        }.sorted { ($0.day, $0.plan.name) < ($1.day, $1.plan.name) }
    }

    /// Money that actually left between two days, oldest first.
    func payments(from start: Day, through end: Day) -> [Payment] {
        var charges: [String: (day: Day, amount: Decimal, currency: String?)] = [:]
        for source in sources {
            for charge in source.charges { charges[charge.id] = (charge.day, charge.amount, charge.currency) }
            for event in source.mail where event.kind == .charge {
                if let amount = event.amount { charges[event.id] = (event.day, amount, event.currency) }
            }
        }
        charges = charges.filter { $0.value.day >= start && $0.value.day <= end }
        return plans.filter(\.isListed).flatMap { plan -> [Payment] in
            ((plan.detection?.chargeIDs ?? []) + (plan.detection?.unbilledIDs ?? [])).compactMap { id in
                charges[id].flatMap { $0.currency ?? plan.currency == plan.currency ? Payment(id: id, plan: plan, day: $0.day, amount: $0.amount) : nil }
            }
        }.sorted { ($0.day, $0.plan.name) < ($1.day, $1.plan.name) }
    }

    /// What subscriptions cost in each of the last `count` months.
    func history(months count: Int, today: Day) -> [Month] {
        let currency = mainCurrency
        let parts = today.components
        let current = Day(parts.year, parts.month, 1)
        var totals: [Int: Decimal] = [:]
        for payment in payments(from: current.adding(months: 1 - count), through: today) where payment.plan.isBill == false && payment.plan.currency == currency {
            let parts = payment.day.components
            totals[Day(parts.year, parts.month, 1).number, default: 0] += payment.amount
        }
        return (0..<count).reversed().map { offset in
            let start = current.adding(months: -offset)
            return Month(start: start, total: totals[start.number] ?? 0)
        }
    }

    func categories(on today: Day) -> [Share] {
        let currency = mainCurrency
        let running = plans.filter { $0.isRunning(on: today) && $0.isBill == false && $0.currency == currency }
        return Dictionary(grouping: running, by: \.category)
            .map { category, plans in
                let dearest = plans.sorted { ($0.monthlyAmount, $1.name) > ($1.monthlyAmount, $0.name) }
                return Share(category: category, monthly: plans.reduce(0) { $0 + $1.monthlyAmount }, names: dearest.map(\.name))
            }
            .sorted { ($0.monthly, $1.category) > ($1.monthly, $0.category) }
    }

    /// The bank lines and emails behind one plan, newest first.
    func evidence(for plan: Plan) -> (charges: [Charge], mail: [BillingEvent]) {
        let ids = plan.evidence
        var seen: Set<String> = []
        let charges = sources.flatMap(\.charges).filter { ids.contains($0.id) && seen.insert($0.id).inserted }
        let mail = sources.flatMap(\.mail).filter { ids.contains($0.id) && seen.insert($0.id).inserted }
        return (charges.sorted { $0.day > $1.day }, mail.sorted { $0.day > $1.day })
    }
}
