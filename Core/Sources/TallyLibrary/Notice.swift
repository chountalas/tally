import Foundation
import TallyCore

/// Something about a subscription worth acting on.
public struct Notice: Identifiable, Sendable, Equatable {
    public enum Kind: Int, Sendable, Comparable {
        case chargedAfterCancelling, trialEnding, paymentFailed, priceRise, doubled, yearlyRenewal

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Stays the same until the facts change, so hiding one keeps it hidden.
    public let id: String
    public let kind: Kind
    public let planID: UUID
    public let title: String
    public let detail: String
}

public extension Library {
    /// Most urgent first, without the ones the person has hidden.
    func notices(on today: Day) -> [Notice] {
        let listed = plans.filter(\.isListed)
        let found = listed.flatMap { notices(about: $0, today: today) } + doubles(in: listed, today: today)
        return found.filter { hiddenNotices.contains($0.id) == false }.sorted { ($0.kind, $0.title) < ($1.kind, $1.title) }
    }

    private func notices(about plan: Plan, today: Day) -> [Notice] {
        var result: [Notice] = []
        func add(_ kind: Notice.Kind, _ day: Day, _ title: String, _ detail: String) {
            result.append(Notice(id: "\(kind)-\(plan.id)-\(day.number)", kind: kind, planID: plan.id, title: title, detail: detail))
        }
        let status = plan.status(on: today)

        if let charge = chargeAfterEnd(of: plan, today: today) {
            add(.chargedAfterCancelling, charge.day, "\(plan.name) charged you after you cancelled",
                "It took \(charge.price ?? "money") on \(charge.day.label(relativeTo: today)). Ask them for a refund, or check that the cancellation went through.")
        }
        guard status == .active || status == .trial, let next = plan.nextDay(on: today) else { return result }

        if status == .trial, next - today <= 14 {
            add(.trialEnding, next, "Your \(plan.name) trial ends \(next.phrase(relativeTo: today))",
                plan.amount.map { "After that it costs \(money($0, plan)) \(plan.cadence.each). Cancel before then if you don’t want it." }
                    ?? "Cancel before then if you don’t want to be charged.")
        }
        if let failed = failedPayment(for: plan), today - failed <= 14 {
            add(.paymentFailed, failed, "\(plan.name) couldn’t take your payment", "They emailed you \(failed.phrase(relativeTo: today)). Update your card, or let it lapse if you’re done with it.")
        }
        if let change = plan.detection?.priceChange, change.new > change.old, today - change.day <= 45, plan.isBill == false {
            let extra = plan.cadence.yearlyAmount(of: change.new - change.old)
            let isComing = change.day > today
            add(.priceRise, change.day, "\(plan.name) \(isComing ? "is going up" : "went up") \(money(change.new - change.old, plan)) \(plan.cadence.each)",
                "From \(money(change.old, plan)) to \(money(change.new, plan)) on \(change.day.label(relativeTo: today)). That’s \(money(extra, plan)) more a year.")
        }
        if plan.cadence == .annual, status == .active, (0...30).contains(next - today), plan.isBill == false {
            add(.yearlyRenewal, next, "\(plan.name) renews for a year \(next.phrase(relativeTo: today))",
                "\(plan.amount.map { "It will charge \(money($0, plan))." } ?? "It will charge you for the whole year.") Cancel before then if you don’t use it any more.")
        }
        return result
    }

    /// Cancelled ahead of a charge, that one is already one too many, but anything up to
    /// the day they said so was fair. Otherwise the last charge was fair too. Either can
    /// land a day or two off. Whatever the currency, and even if a receipt names no price.
    private func chargeAfterEnd(of plan: Plan, today: Day) -> (day: Day, price: String?)? {
        guard let ended = plan.edits.endedOn else { return nil }
        let first = plan.edits.cancelledOn.map { max(ended.adding(days: -2), $0.adding(days: 1)) } ?? ended.adding(days: 3)
        let evidence = evidence(for: plan)
        let charges = evidence.charges.map { ($0.day, $0.amount as Decimal?, $0.currency as String?) }
            + evidence.mail.filter { $0.kind == .charge }.map { ($0.day, $0.amount, $0.currency) }
        return charges.filter { $0.0 >= max(first, today.adding(days: -60)) && $0.0 <= today }.max { $0.0 < $1.0 }.map { day, amount, currency in
            (day, amount.map { $0.formatted(.currency(code: plan.edits.currency ?? currency ?? plan.currency)) })
        }
    }

    private func doubles(in listed: [Plan], today: Day) -> [Notice] {
        let running = listed.filter { $0.isRunning(on: today) && $0.isBill == false && $0.serviceID != nil }
        return Dictionary(grouping: running) { $0.serviceID ?? "" }.values.compactMap { same in
            guard same.count > 1, let first = same.min(by: { $0.added < $1.added }) else { return nil }
            let total = same.filter { $0.currency == first.currency }.reduce(Decimal(0)) { $0 + $1.monthlyAmount }
            return Notice(
                id: "doubled-\(first.serviceID ?? "")-\(same.count)", kind: .doubled, planID: first.id,
                title: "You pay for \(first.name) \(same.count == 2 ? "twice" : "\(same.count) times")",
                detail: "Together they cost \(money(total, first)) a month. That’s fine if you mean to have \(same.count) plans."
            )
        }
    }

    /// A failed payment with no successful charge after it.
    private func failedPayment(for plan: Plan) -> Day? {
        guard let detection = plan.detection else { return nil }
        let ids = Set(detection.emailIDs)
        let events = sources.flatMap(\.mail).filter { ids.contains($0.id) }
        guard let failed = events.filter({ $0.kind == .paymentFailed }).map(\.day).max(), detection.lastDay <= failed else { return nil }
        return events.contains { $0.kind == .charge && $0.day > failed } ? nil : failed
    }

    private func money(_ amount: Decimal?, _ plan: Plan) -> String {
        (amount ?? 0).formatted(.currency(code: plan.currency))
    }
}

public extension Cadence {
    /// "a month", "every 2 weeks"
    var each: String {
        switch self {
        case .weekly: "a week"
        case .biweekly: "every 2 weeks"
        case .fourWeeks: "every 4 weeks"
        case .monthly: "a month"
        case .bimonthly: "every 2 months"
        case .quarterly: "every 3 months"
        case .semiannual: "every 6 months"
        case .annual: "a year"
        }
    }

    /// "Monthly", "Every 2 weeks"
    var title: String {
        switch self {
        case .weekly: "Weekly"
        case .biweekly: "Every 2 weeks"
        case .fourWeeks: "Every 4 weeks"
        case .monthly: "Monthly"
        case .bimonthly: "Every 2 months"
        case .quarterly: "Every 3 months"
        case .semiannual: "Every 6 months"
        case .annual: "Yearly"
        }
    }
}

public extension Day {
    /// "May 4", with the year unless it is this one or the date is coming up.
    func label(relativeTo today: Day) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return date().formatted(components.year == today.components.year || (0..<300).contains(self - today) ? style : style.year())
    }

    /// "today", "tomorrow", "in 5 days", "3 days ago", or "on May 4".
    func phrase(relativeTo today: Day) -> String {
        switch self - today {
        case 0: "today"
        case 1: "tomorrow"
        case -1: "yesterday"
        case 2...14: "in \(self - today) days"
        case -14 ... -2: "\(today - self) days ago"
        default: "on \(label(relativeTo: today))"
        }
    }
}
