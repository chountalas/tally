import Foundation

/// Weighs one business's evidence and decides what, if anything, it is.
struct Judge {
    let group: Group
    let insight: MerchantInsight?
    let coverage: [String: Day]
    let today: Day

    private var kind: ServiceKind? { group.service?.kind }
    private var saysRecurring: Bool { group.recurringIDs.isEmpty == false }

    /// One recurring line at a shop that also sells one-off things says nothing
    /// about the rest of them.
    private func saysRecurring(_ pattern: Pattern) -> Bool {
        kind == .mixed ? pattern.charges.contains { group.recurringIDs.contains($0.id) } : saysRecurring
    }

    private var looksInPerson: Bool { group.descriptors.filter(\.looksInPerson).count * 2 > max(1, group.descriptors.count) }
    private var proof: [BillingEvent] { group.emails.filter(\.provesRecurring) }
    /// `SQ *CRAVE COOKIES` and `PANDORA #1234` are shops that share a service's
    /// name. Only a steady rhythm makes up for being paid at a till.
    private var couldBeAShop: Bool { looksInPerson && saysRecurring == false && proof.isEmpty }

    /// A named shop or restaurant, unless something explicitly says membership.
    /// A standing transfer calls itself recurring too, but buys nothing.
    private var isEverydaySpending: Bool {
        guard kind == .spending else { return false }
        if group.service?.id == "transfers" { return group.descriptors.contains { $0.searchText.contains("MEMBER") } == false }
        return saysRecurring == false && proof.isEmpty
    }

    func detections() -> [Detection] {
        if isEverydaySpending { return [] }
        let source = timeline()
        var patterns = PatternFinder.patterns(in: source, isKnownPlan: kind == .subscription, isBill: kind == .bill)
        if kind == .subscription || kind == .bill { patterns = joinRestarts(patterns) }
        patterns = patterns.map(withoutYearlySwitch)

        var found = patterns.compactMap(detection(from:))
        if let newer = newerPlan(than: &found, in: source, patterns: patterns) { found.append(newer) }
        if found.isEmpty, let single = singleCharge(in: source) { found = [single] }
        if found.isEmpty, let fromEmail = emailOnly() { found = [fromEmail] }
        // Two plans billed the same day differ only by price.
        let shared = Dictionary(grouping: found, by: \.id).filter { $0.value.count > 1 }.keys
        for index in found.indices where shared.contains(found[index].id) { found[index].id += "-\(found[index].amount)" }
        for index in found.indices where found[..<index].contains(where: { $0.id == found[index].id }) { found[index].id += "-\(index)" }
        let unbilled = Set(group.unbilled.map(\.id))
        return found.map { plan in
            let emails = emails(about: plan, among: found)
            var detection = applyEmailState(plan, from: emails)
            detection.unbilledIDs = unbilled.intersection(emails.map(\.id)).union(detection.unbilledIDs).sorted()
            return detection
        }
    }

    /// Emails that concern this plan. With several plans at one company, an
    /// email that can't be pinned to exactly one changes none of them.
    private func emails(about plan: Detection, among plans: [Detection]) -> [BillingEvent] {
        guard plans.count > 1 else { return group.emails }
        return group.emails.filter { email in
            if let charge = group.paid[email.id] { return plan.chargeIDs.contains(charge) }
            let running = plans.filter { wasRunning($0, on: email.day) }
            return (running.count == 1 ? running : running.filter { concerns(email, $0) }).map(\.id) == [plan.id]
        }
    }

    /// A plan that stopped long before an email arrived has no part in it.
    private func wasRunning(_ plan: Detection, on day: Day) -> Bool {
        guard day >= plan.firstDay.adding(days: -31) else { return false }
        return plan.status != .ended || day - plan.cadence.next(after: plan.lastDay, anchor: plan.billingDay) <= Self.grace(for: plan.cadence)
    }

    private func concerns(_ email: BillingEvent, _ plan: Detection) -> Bool {
        if let amount = email.kind == .priceChange ? email.oldAmount ?? email.amount : email.amount { return amount == plan.amount }
        guard let day = email.effectiveDay else { return false }
        // Checked against the whole schedule: once a cancelled plan's last day
        // passes, its next due day has moved on to a month it won't reach.
        let due = plan.cadence.upcoming(after: plan.lastDay, onOrAfter: day.adding(days: -3), anchor: plan.billingDay)
        return abs(day - due) <= 3
    }

    /// Built from what defines a plan, its schedule and billing day, so adding
    /// older history never hands one plan's id to another.
    private func planID(_ cadence: Cadence, on day: Day, anchor: Int? = nil) -> String {
        let phase: String
        if let months = cadence.months {
            let billingDay = anchor ?? day.components.day
            // The month it was due, since what is due on the 31st can post on the 1st.
            let due = [-1, 0, 1].map { day.adding(months: $0, anchor: billingDay) }.min { abs($0 - day) < abs($1 - day) } ?? day
            // Two yearly plans can share a day of the month but not the month.
            let month = months == 1 ? "" : "\((due.components.year * 12 + due.components.month - 1) % months + 1)."
            phase = month + "\(billingDay)"
        } else {
            let length = cadence.approximateDays
            phase = "\((day.number % length + length) % length)"
        }
        return "\(group.key)|\(group.currency)|\(cadence.rawValue)-\(phase)"
    }

    func skipReason() -> String? {
        if kind == .spending { return group.service?.isGeneric == true ? group.service?.name ?? "Everyday spending" : "Everyday shopping" }
        if kind == .usage { return "Pay-as-you-go top-ups, no fixed schedule" }
        return PatternFinder.patterns(in: group.charges).isEmpty
            ? "No regular schedule across \(group.charges.count) charges"
            : "Repeats, but nothing suggests a subscription"
    }

    // MARK: Building blocks

    /// Bank charges, plus receipts for charges no bank line covers.
    private func timeline() -> [Charge] {
        group.charges + group.unbilled.map { email in
            Charge(id: Self.emailPrefix + email.id, day: email.day, amount: email.amount ?? 0, currency: group.currency, descriptor: email.merchant, account: "email")
        }
    }

    /// Moving to a yearly plan on the billing day looks like one more monthly
    /// charge at many times the price.
    private func withoutYearlySwitch(_ pattern: Pattern) -> Pattern {
        guard kind == .subscription, pattern.cadence == .monthly, pattern.charges.count >= 3, isYearlyPrice(pattern.last.amount, of: pattern.charges[pattern.charges.count - 2].amount) else { return pattern }
        return Pattern(
            charges: pattern.charges.dropLast(), cadence: pattern.cadence, anchor: pattern.anchor, purity: pattern.purity, regularity: pattern.regularity, skipped: pattern.skipped
        )
    }

    private func isYearlyPrice(_ price: Decimal, of monthly: Decimal) -> Bool { price >= monthly * 5 && price <= monthly * 14 }

    /// The latest charge, when no schedule explains it yet: a switch to yearly
    /// billing, or a fresh start after everything before it had ended.
    private func newerPlan(than found: inout [Detection], in source: [Charge], patterns: [Pattern]) -> Detection? {
        let used = Set(patterns.flatMap { $0.charges.map(\.id) })
        guard kind == .subscription, found.isEmpty == false, let newest = source.max(by: { ($0.day, $0.id) < ($1.day, $1.id) }), used.contains(newest.id) == false,
              found.allSatisfy({ $0.lastDay < newest.day }), var plan = singleCharge(in: [newest]) else { return nil }
        let monthly = found.indices.filter { found[$0].cadence == .monthly && found[$0].status != .ended }
        if monthly.isEmpty {
            // Back on the same schedule after a gap is the same subscription.
            guard found.allSatisfy({ $0.status == .ended }) else { return plan }
            if let old = found.indices.filter({ found[$0].cadence == plan.cadence }).max(by: { found[$0].lastDay < found[$1].lastDay }) {
                let earlier = found.remove(at: old)
                plan.firstDay = earlier.firstDay
                plan.chargeIDs = earlier.chargeIDs + source.filter { $0.day > earlier.lastDay && $0.id.hasPrefix(Self.emailPrefix) == false }.map(\.id)
            }
            return plan
        }
        guard monthly.count == 1, isYearlyPrice(newest.amount, of: found[monthly[0]].amount) else { return nil }
        found[monthly[0]].status = .ended
        found[monthly[0]].nextDay = nil
        return plan
    }

    static let emailPrefix = "email:"

    /// Cancelled in March and back in June is one subscription with a gap.
    private func joinRestarts(_ patterns: [Pattern]) -> [Pattern] {
        var result: [Pattern] = []
        for pattern in patterns.sorted(by: { $0.charges[0].day < $1.charges[0].day }) {
            if let last = result.last, last.cadence == pattern.cadence, last.last.day < pattern.charges[0].day {
                result[result.count - 1] = Pattern(
                    charges: last.charges + pattern.charges, cadence: pattern.cadence, anchor: pattern.anchor,
                    purity: pattern.purity, regularity: pattern.regularity, skipped: 0
                )
            } else {
                result.append(pattern)
            }
        }
        return result
    }

    private func detection(from pattern: Pattern) -> Detection? {
        // Weekly therapy and fortnightly transfers repeat perfectly too.
        if hasIdentity == false, pattern.cadence == .weekly || pattern.cadence == .biweekly || pattern.last.value < 1 { return nil }
        let (score, reasons) = score(pattern)
        let isBill = kind == .bill
        let threshold = isBill ? 1.0 : 1.2
        guard score >= threshold else { return nil }

        var verdict: Detection.Verdict = isBill ? .bill : (score >= 2.6 ? .subscription : .unsure)
        // Rent to a private landlord looks exactly like a small online service.
        // Without one hint of what the business is, ask.
        if verdict == .subscription, hasIdentity == false { verdict = .unsure }
        // A catalog row for "gyms" can't tell a membership from drop-in classes.
        let isMembership = saysRecurring(pattern) || proof.isEmpty == false || pattern.cadence.months != nil && pattern.charges.count >= 3 && max(pattern.purity, pattern.regularity) >= 0.95
        if verdict == .subscription, group.service?.isGeneric == true, isMembership == false { verdict = .unsure }
        if verdict == .subscription, isHearsay || couldBeAShop && pattern.charges.count < 3 { verdict = .unsure }

        let last = pattern.last
        let state = status(last: last, cadence: pattern.cadence, anchor: pattern.anchor)
        return Detection(
            id: planID(pattern.cadence, on: last.day, anchor: pattern.anchor),
            name: displayName(for: pattern),
            plan: nil,
            serviceID: group.service?.id,
            category: category,
            verdict: verdict,
            status: state.status,
            confidence: 1 / (1 + exp(-(score - 1.2))),
            reasons: reasons,
            amount: last.amount,
            isVariable: isVariable(pattern),
            currency: group.currency,
            cadence: pattern.cadence,
            billingDay: pattern.anchor,
            firstDay: pattern.charges[0].day,
            lastDay: last.day,
            nextDay: state.next,
            priceChange: priceChange(in: pattern),
            chargeIDs: pattern.charges.map(\.id).filter { $0.hasPrefix(Self.emailPrefix) == false },
            emailIDs: [],
            unbilledIDs: pattern.charges.filter { $0.id.hasPrefix(Self.emailPrefix) }.map { String($0.id.dropFirst(Self.emailPrefix.count)) },
            manageURL: manageURL
        )
    }

    /// Known only from its own emails. A stranger can send those, so ask. Apple
    /// and Google only send receipts for things that were bought.
    private var isHearsay: Bool {
        group.service == nil && group.charges.isEmpty && group.emails.contains { $0.store == .apple || $0.store == .google } == false
    }

    /// Anything that says what this business is, beyond the charges' rhythm.
    private var hasIdentity: Bool {
        (kind != nil && kind != .spending) || saysRecurring || proof.isEmpty == false || group.isOpaque
            || group.descriptors.contains { $0.processor?.favoursSubscriptions ?? false }
            || (insight.map { $0.isSubscription && $0.confidence >= 0.8 } ?? false)
            || bankCategoryLean > 0
    }

    private func score(_ pattern: Pattern) -> (Double, [String]) {
        let count = pattern.charges.count
        let known = kindScore(pattern)
        var score = known.score + contextScore(pattern) + repetitionScore(count, cadence: pattern.cadence) + pattern.regularity - 0.6
        var reasons = [known.reason, "\(count) charges, \(pattern.cadence.phrase)"].compactMap(\.self)

        if isVariable(pattern) {
            score -= kind == .bill || kind == .usage ? 0 : 0.9
        } else if count >= 2 {
            score += 0.7
            if priceChange(in: pattern) == nil { reasons.append(pattern.priceVariation == 0 ? "Same price every time" : "Steady price") }
        }
        if saysRecurring(pattern) {
            score += 1.6
            reasons.append("The bank line calls it recurring")
        }
        if proof.isEmpty == false {
            score += 3
            reasons.append("Confirmed by \(proof.count == 1 ? "an email" : "\(proof.count) emails")")
        }
        if let insight, insight.confidence > 0 {
            score += (insight.isSubscription ? 1.6 : -2) * insight.confidence
            if insight.isSubscription, insight.confidence > 0.4 { reasons.append("Recognised as \(insight.name)") }
        }
        return (score, reasons)
    }

    /// What the catalog already knows about this business.
    private func kindScore(_ pattern: Pattern) -> (score: Double, reason: String?) {
        switch kind {
        case .subscription: (2.6, "\(group.name) is a subscription service")
        case .mixed: (group.service?.monthlyPrice?.contains(monthlyValue(pattern)) == true ? 1.3 : 0, nil)
        case .usage: (0.6, "Usage-based service billed on a schedule")
        case .bill: (1, "Regular \(category.lowercased()) bill")
        case .spending: (-1, nil)
        case nil: (pattern.last.value >= 500 ? -1 : 0, nil)
        }
    }

    /// How the money moved: through an app store, at a till, once a week.
    private func contextScore(_ pattern: Pattern) -> Double {
        var score = bankCategoryLean
        if let processor = group.descriptors.compactMap(\.processor).first {
            if processor.favoursSubscriptions { score += 0.9 }
            if processor.isPointOfSale { score -= 1.6 }
        }
        if group.isOpaque { score += 1.4 }
        if looksInPerson { score -= 1.2 }
        // Weekly habits outnumber weekly subscriptions.
        if pattern.cadence == .weekly || pattern.cadence == .biweekly, kind != .subscription { score -= 0.8 }
        return score
    }

    private func repetitionScore(_ count: Int, cadence: Cadence) -> Double {
        switch count {
        case 2: cadence == .annual ? 0.9 : 0.3
        case 3: 1.2
        case 4: 1.7
        case 5...7: 2.1
        default: 2.5
        }
    }

    private var bankCategoryLean: Double {
        let categories = group.charges.compactMap { $0.bankCategory?.lowercased() }
        guard let category = categories.last else { return 0 }
        if Self.subscriptionCategories.contains(where: category.contains) { return 1 }
        if Self.spendingCategories.contains(where: category.contains) { return -1.4 }
        return 0
    }

    private static let subscriptionCategories = ["subscription", "software", "streaming", "membership", "digital", "television", "music", "news", "cloud"]
    private static let spendingCategories = [
        "restaurant", "dining", "food", "grocer", "gas", "fuel", "travel", "transfer", "atm", "shopping", "merchandise", "automotive", "coffee", "payment", "medical", "health care", "rent", "mortgage", "fees"
    ]

    // MARK: One charge

    /// One charge from a known service is a subscription that just started, or
    /// a yearly plan that has only billed once in this history.
    private func singleCharge(in charges: [Charge]) -> Detection? {
        guard let last = charges.max(by: { $0.day < $1.day }), let service = group.service, service.kind == .subscription else {
            return recurringSingle(in: charges)
        }
        let cadence = explicitCadence ?? inferredCadence(price: last.value, range: service.monthlyPrice)
        let state = status(last: last, cadence: cadence, anchor: nil)
        // An old one-off from a service sold monthly says little about today.
        if state.status == .ended, charges.count == 1, proof.isEmpty { return nil }
        let isPlausible = service.monthlyPrice.map { range in
            let monthly = NSDecimalNumber(decimal: cadence.monthlyAmount(of: last.amount)).doubleValue
            return monthly >= range.lowerBound * 0.5 && monthly <= range.upperBound * 1.6
        } ?? true
        return make(
            from: last, all: charges, cadence: cadence, state: state,
            verdict: isPlausible && couldBeAShop == false || proof.isEmpty == false ? .subscription : .unsure,
            confidence: isPlausible ? 0.78 : 0.5,
            reasons: ["\(service.name) is a subscription service", charges.count == 1 ? "First charge Tally has seen" : "\(charges.count) charges so far"]
        )
    }

    private func recurringSingle(in charges: [Charge]) -> Detection? {
        guard let last = charges.max(by: { $0.day < $1.day }), saysRecurring || proof.isEmpty == false, kind != .bill, kind != .usage else { return nil }
        let cadence = explicitCadence ?? observedCadence(in: charges) ?? (last.value >= 60 ? .annual : .monthly)
        let state = status(last: last, cadence: cadence, anchor: nil)
        if state.status == .ended, proof.isEmpty { return nil }
        return make(
            from: last, all: charges, cadence: cadence, state: state,
            verdict: proof.isEmpty || isHearsay ? .unsure : .subscription,
            confidence: proof.isEmpty ? 0.5 : 0.85,
            reasons: [proof.isEmpty ? "The bank line calls it recurring" : "Confirmed by \(proof.count == 1 ? "an email" : "\(proof.count) emails")"]
        )
    }

    /// The gap between the last charge and the one before it, or the next order
    /// an email has announced. Pet food and coffee rarely keep to exact months.
    private func observedCadence(in charges: [Charge]) -> Cadence? {
        let days = Set(charges.map(\.day) + proof.compactMap(\.effectiveDay)).sorted()
        guard days.count >= 2 else { return nil }
        let gap = days[days.count - 1] - days[days.count - 2]
        return gap < 20 ? nil : Cadence.allCases.min { abs($0.approximateDays - gap) < abs($1.approximateDays - gap) }
    }

    private func inferredCadence(price: Double, range: ClosedRange<Double>?) -> Cadence {
        guard let range else { return .monthly }
        if price <= range.upperBound * 1.3 { return .monthly }
        // Yearly plans usually cost eight to twelve months' worth.
        return price >= range.lowerBound * 6 ? .annual : .monthly
    }

    // MARK: Email only

    private func emailOnly() -> Detection? {
        let isVerified = group.emails.isEmpty == false
        let emails = isVerified ? group.emails : group.unverifiedEmails
        let relevant = emails.filter { $0.provesRecurring && [.paymentFailed, .trialEnded].contains($0.kind) == false }.sorted { $0.day < $1.day }
        guard let latest = relevant.last, kind != .bill, kind != .usage else { return nil }
        // One stray notice is likelier spam than a subscription.
        guard isVerified || relevant.count >= 2 else { return nil }
        // A trial that ran out, with nothing since about a plan.
        let lapsed = emails.filter { $0.kind == .trialEnded }.map(\.day).max().flatMap { over in relevant.allSatisfy { $0.day < over || $0.day == over && $0.kind == .trial } ? over : nil }
        // A price or a schedule is the least that makes a useful entry.
        guard let amount = relevant.last(where: { $0.amount != nil })?.amount ?? nil else {
            guard kind == .subscription || [.trial, .renewalNotice, .started, .charge].contains(latest.kind) else { return nil }
            // Old and priceless is a question nobody can use. That a trial is
            // over still has to reach a plan the person said yes to.
            return emailDetection(relevant, latest: latest, amount: 0, endedOn: lapsed).flatMap { $0.status == .ended && lapsed == nil ? nil : $0 }
        }
        return emailDetection(relevant, latest: latest, amount: amount, endedOn: lapsed)
    }

    private func emailDetection(_ relevant: [BillingEvent], latest: BillingEvent, amount: Decimal, endedOn: Day?) -> Detection? {
        let cadence = explicitCadence ?? inferredCadence(price: NSDecimalNumber(decimal: amount).doubleValue, range: group.service?.monthlyPrice)
        let anchorDay = relevant.last { $0.kind == .charge || $0.kind == .started }?.day ?? latest.day
        let due = relevant.last { $0.effectiveDay != nil && $0.kind != .canceled }?.effectiveDay ?? cadence.next(after: anchorDay)
        // Many services never send receipts, so their silence proves little. It
        // means more for a yearly plan, whose renewal is worth an email.
        let silence = today - max(due, latest.day)
        let isStale = endedOn != nil || silence > (cadence.approximateDays >= 180 ? 60 : 200)
        let isFresh = silence <= (cadence.approximateDays >= 180 ? 30 : 100)
        let next = due >= today ? due : cadence.upcoming(after: due, onOrAfter: today)
        let isCertain = amount > 0 && isFresh && latest.isSenderVerified && isHearsay == false && (latest.kind == .trial || Self.isAboutTrial(latest) == false)
        return Detection(
            id: planID(cadence, on: due),
            name: group.name, plan: nil, serviceID: group.service?.id, category: category,
            verdict: isCertain ? .subscription : .unsure,
            status: isStale ? .ended : .active,
            confidence: amount > 0 ? 0.9 : 0.55,
            reasons: [latest.isSenderVerified
                ? "Confirmed by \(relevant.count == 1 ? "an email" : "\(relevant.count) emails")"
                : "Mentioned in \(relevant.count) emails from an address Tally can't match to it"],
            amount: amount, isVariable: false, currency: group.currency, cadence: cadence,
            firstDay: relevant[0].day, lastDay: anchorDay, nextDay: isStale ? nil : next, endedOn: endedOn, priceChange: nil,
            chargeIDs: [], emailIDs: relevant.map(\.id), manageURL: manageURL
        )
    }

    // MARK: State

    private var explicitCadence: Cadence? {
        let paid = group.charges.map(\.value) + group.emails.filter { $0.kind == .charge }.compactMap { $0.amount.map { NSDecimalNumber(decimal: $0).doubleValue } }
        return group.emails.sorted { $0.day < $1.day }.last { email in
            guard email.cadence != nil else { return false }
            // A trial of a bigger plan says nothing about the one being paid for.
            guard paid.isEmpty == false, Self.isAboutTrial(email) else { return true }
            guard let price = email.amount.map({ NSDecimalNumber(decimal: $0).doubleValue }) else { return false }
            return paid.contains { abs($0 - price) <= price * 0.15 }
        }?.cadence
    }

    /// "Your trial has ended" can only sound like the start of a paid plan.
    private static func isAboutTrial(_ email: BillingEvent) -> Bool {
        [.trial, .trialEnded].contains(email.kind) || email.kind == .started && email.subject.lowercased().contains("trial")
    }

    /// Emails state what charges can only imply: trials, cancellations, plan
    /// names, exact renewal days and price rises that haven't hit yet.
    private func applyEmailState(_ original: Detection, from emails: [BillingEvent]) -> Detection {
        var detection = original
        // A plan that is being paid for isn't on trial. The email is about another
        // one, unless all that was paid is the dollar that checks a new card.
        let paid = group.charges.filter { original.chargeIDs.contains($0.id) }.map { (day: $0.day, amount: $0.value) }
            + emails.filter { $0.kind == .charge }.map { (day: $0.day, amount: $0.amount.map { NSDecimalNumber(decimal: $0).doubleValue } ?? .infinity) }
        let paidSince = original.status == .active && (paid.count > 1 || paid.contains { $0.amount > 1 }) ? paid.map(\.day).min() : nil
        let isOwnTrial = { (email: BillingEvent) in paidSince.map { $0 >= email.day } ?? true }
        let events = emails.filter { email in
            if Self.isAboutTrial(email) { return isOwnTrial(email) }
            guard email.kind == .canceled, email.subject.lowercased().contains("trial"), isOwnTrial(email) == false else { return true }
            // Cancelling a trial ends this plan only while its own trial runs and
            // nothing was paid since it began. What the trial itself cost can
            // reach the bank days later.
            return emails.contains { trial in
                trial.kind == .trial && isOwnTrial(trial) && email.day <= trial.effectiveDay ?? trial.day.adding(days: 31)
                    && paid.contains { $0.day > trial.day.adding(days: 4) } == false
            }
        }.sorted { $0.day < $1.day }
        guard events.isEmpty == false else { return detection }
        detection.emailIDs = events.map(\.id)

        detection.plan = events.last { $0.plan != nil }?.plan
        if group.service == nil, let merchant = events.last?.merchant { detection.name = merchant }

        if let latest = events.last(where: { $0.effectiveDay != nil && $0.kind != .canceled }), let due = latest.effectiveDay, due >= today, detection.status != .ended {
            detection.nextDay = due
        }
        if let trial = events.last(where: { $0.kind == .trial }), let ends = trial.effectiveDay, ends >= today,
           events.contains(where: { $0.kind == .charge && $0.day > trial.day }) == false, hasPaid(detection, after: trial.day) == false {
            detection.status = .trial
            detection.nextDay = ends
            detection.reasons.append("Free trial until \(ends.short)")
        }
        if let change = events.last(where: { $0.kind == .priceChange }), let new = change.amount, let old = change.oldAmount, old != new, today - change.day < 400,
           detection.priceChange?.new != new {
            let starts = change.effectiveDay ?? change.day
            detection.priceChange = .init(old: old, new: new, day: starts)
            if starts <= today, detection.lastDay < starts { detection.amount = new }
        }
        if let canceled = events.last(where: { $0.kind == .canceled }) {
            let resumed = events.contains { $0.day > canceled.day && ($0.kind == .charge || $0.kind == .started) }
                || hasPaid(detection, after: canceled.day.adding(days: 5))
            if resumed == false {
                // The renewal it was heading for on the day it was cancelled.
                // The next one counted from today would move with every scan.
                let stated = events.filter { $0.kind != .canceled && $0.kind != .priceChange }.compactMap(\.effectiveDay).last { $0 >= canceled.day }
                let until = canceled.effectiveDay ?? stated ?? detection.cadence.upcoming(after: detection.lastDay, onOrAfter: canceled.day, anchor: detection.billingDay)
                detection.status = until >= today ? .ending : .ended
                detection.nextDay = until >= today ? until : nil
                detection.endedOn = until
                detection.reasons.append("Cancelled \(canceled.day.short)")
            }
        }
        return detection
    }

    private func hasPaid(_ plan: Detection, after day: Day) -> Bool {
        group.charges.contains { $0.day > day && plan.chargeIDs.contains($0.id) }
    }

    private func status(last: Charge, cadence: Cadence, anchor: Int?) -> (status: Detection.Status, next: Day?) {
        // Silence only means "stopped" for days the paying account's history covers.
        let seenUntil = last.account == "email" ? today : coverage[last.account] ?? today
        let due = cadence.next(after: last.day, anchor: anchor)
        if min(today, seenUntil) - due > Self.grace(for: cadence) { return (.ended, nil) }
        return (.active, due >= today ? due : cadence.upcoming(after: last.day, onOrAfter: today, anchor: anchor))
    }

    private static func grace(for cadence: Cadence) -> Int {
        switch cadence {
        case .weekly: 7
        case .biweekly, .fourWeeks, .monthly: 12
        case .bimonthly, .quarterly: 20
        case .semiannual, .annual: 30
        }
    }

    // MARK: Details

    private var category: String {
        group.service?.category ?? insight?.category ?? (group.isOpaque ? "App Store" : "Other")
    }

    private var manageURL: URL? {
        if let url = group.service?.manageURL { return url }
        if group.key == "apple-bill" { return URL(string: "https://apps.apple.com/account/subscriptions") }
        if group.key == "google-play" { return URL(string: "https://play.google.com/store/account/subscriptions") }
        return nil
    }

    private func displayName(for pattern: Pattern) -> String {
        if group.service == nil, let insight, insight.confidence >= 0.7 || insight.isTidierSpelling(of: group.name) { return insight.name }
        return group.name
    }

    private func isVariable(_ pattern: Pattern) -> Bool {
        pattern.charges.count >= 3 && pattern.priceVariation > 0.45
    }

    private func monthlyValue(_ pattern: Pattern) -> Double {
        NSDecimalNumber(decimal: pattern.cadence.monthlyAmount(of: pattern.last.amount)).doubleValue
    }

    private func priceChange(in pattern: Pattern) -> Detection.PriceChange? {
        guard isVariable(pattern) == false else { return nil }
        for index in pattern.charges.indices.dropFirst().reversed() {
            let (old, new) = (pattern.charges[index - 1], pattern.charges[index])
            // Under 4% is tax or exchange rate, not a decision by the company.
            if abs(new.value - old.value) > max(0.3, old.value * 0.04) {
                return today - new.day < 400 ? .init(old: old.amount, new: new.amount, day: new.day) : nil
            }
        }
        return nil
    }

    private func make(
        from last: Charge, all: [Charge], cadence: Cadence, state: (status: Detection.Status, next: Day?),
        verdict: Detection.Verdict, confidence: Double, reasons: [String]
    ) -> Detection {
        Detection(
            id: planID(cadence, on: last.day),
            name: group.name, plan: nil, serviceID: group.service?.id, category: category, verdict: verdict, status: state.status,
            confidence: confidence, reasons: reasons, amount: last.amount, isVariable: false, currency: group.currency, cadence: cadence,
            firstDay: all.map(\.day).min() ?? last.day, lastDay: last.day, nextDay: state.next, priceChange: nil,
            chargeIDs: all.map(\.id).filter { $0.hasPrefix(Self.emailPrefix) == false }, emailIDs: [], manageURL: manageURL
        )
    }
}

extension Cadence {
    var phrase: String {
        switch self {
        case .weekly: "a week apart"
        case .biweekly: "two weeks apart"
        case .fourWeeks: "four weeks apart"
        case .monthly: "a month apart"
        case .bimonthly: "two months apart"
        case .quarterly: "three months apart"
        case .semiannual: "six months apart"
        case .annual: "a year apart"
        }
    }
}

extension Day {
    /// `Jan 4`, or `Jan 4, 2027` when the year isn't obvious.
    var short: String {
        let parts = components
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[parts.month - 1]) \(parts.day), \(parts.year)"
    }
}
