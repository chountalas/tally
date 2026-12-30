import Foundation
import TallyCore

/// Somewhere Tally looks for subscriptions, with everything it found there.
/// Removing a source removes its data with it.
public struct Source: Identifiable, Codable, Sendable, Equatable {
    public enum Kind: Codable, Sendable, Equatable {
        case mail(host: String, address: String)
        /// A Gmail account the person signed in to on Google's own page.
        case google(address: String)
        /// Every account in Apple Mail, read from this Mac.
        case appleMail
        case bank
        case file

        /// The first version of the saved list that can hold it. An older Tally then
        /// says the list is newer, and doesn't take it for a damaged one.
        var listVersion: Int {
            switch self {
            case .mail, .bank, .file: 1
            case .appleMail: 2
            case .google: 3
            }
        }
    }

    public let id: UUID
    public let kind: Kind
    public var name: String
    public let added: Day
    public var lastChecked: Date?
    /// The last day a bank has answered for in full. The next update starts
    /// from here, so a day it left out is asked for again. For email, the last
    /// day all of it was read.
    public var completeThrough: Day?
    /// Accounts whose whole history has been read. A card the person adds at
    /// the bank feed later is missing here, so its past gets read too.
    public var readAccounts: Set<String> = []
    /// Emails a long check has read so far. One that was cut off goes on from there,
    /// and one that got to the end forgets them.
    public var readSoFar: Set<String>?
    /// Why the last update failed, or what the bank wants the person to know.
    public var problem: String?
    public var trouble: Trouble?
    public var accounts: [String] = []
    public internal(set) var charges: [Charge] = []
    public internal(set) var mail: [BillingEvent] = []

    /// What kind of problem it is. Lists saved before Tally kept this don't say.
    public enum Trouble: String, Codable, Sendable {
        /// The password or the access stopped working, so checking again won't help.
        case signIn
        case failed
        /// The check worked. The bank has something to say.
        case notice
    }

    public init(id: UUID = UUID(), kind: Kind, name: String, added: Day) {
        self.id = id
        self.kind = kind
        self.name = name
        self.added = added
    }
}

/// Everything Tally knows. A plain value, saved as one file on this device.
public struct Library: Codable, Sendable, Equatable {
    public struct Settings: Codable, Sendable, Equatable {
        /// Days before a charge to send a reminder. `nil` turns reminders off.
        public var reminderDays: Int? = 2
        public var remindsAboutBills = false
        /// Send names Tally doesn't know to Claude, with the person's own key.
        public var asksClaude = false

        public init() {}
    }

    /// Goes up with every kind of source that is added. See `Source.Kind.listVersion`.
    static let currentVersion = 3

    var version = 1
    public private(set) var plans: [Plan] = []
    public private(set) var sources: [Source] = []
    /// Regular spending that was left out, and why.
    public private(set) var skipped: [Skipped] = []
    /// What an outside model said about businesses the catalog doesn't know.
    public private(set) var insights: [String: MerchantInsight] = [:]
    public var hiddenNotices: Set<String> = []
    public var settings = Settings()

    public init() {}

    public var isEmpty: Bool { plans.isEmpty && sources.isEmpty }

    // MARK: Sources

    public mutating func add(_ source: Source) {
        sources.append(source)
    }

    /// Its subscriptions go the next time findings are applied.
    public mutating func removeSource(_ id: UUID) {
        sources.removeAll { $0.id == id }
    }

    public mutating func updateSource(_ id: UUID, _ change: (inout Source) -> Void) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        change(&sources[index])
    }

    /// Whether Google may cancel the new key of a sign-in that stopped halfway. It then cancels every
    /// key that account gave Tally, so not while the one listed here may still work. Without an
    /// address, it could be any of them.
    public func mayCancelGoogleKey(for address: String?, hasKey: (Source) -> Bool) -> Bool {
        sources.allSatisfy { source in
            guard case .google(let listed) = source.kind, address == nil || listed == address else { return true }
            // Google turned the saved key down. If there is none here, another device may have one.
            return source.trouble == .signIn && hasKey(source)
        }
    }

    /// Files new data and looks for subscriptions again.
    public mutating func record(charges: [Charge] = [], mail: [BillingEvent] = [], from id: UUID, today: Day = .today()) {
        file(charges: charges, mail: mail, from: id)
        refresh(today: today)
    }

    /// Files new data under its source. Seeing the same item twice is normal,
    /// since every update looks back a few days. `isWhole` is for a source that was
    /// read from the start: what it says about a sender then replaces what an
    /// earlier Tally, with looser rules, had made of the same email.
    public mutating func file(charges: [Charge] = [], mail: [BillingEvent] = [], from id: UUID, isWhole: Bool = false) {
        // The same email can be in two accounts, and only one of them may be able to vouch for its sender.
        let vouched: (BillingEvent, BillingEvent) -> BillingEvent = { $0.isSenderVerified && $1.isSenderVerified == false ? $0 : $1 }
        updateSource(id) { source in
            source.charges = Self.merged(source.charges, charges).sorted { ($0.day, $0.id) < ($1.day, $1.id) }
            let mail = isWhole ? Self.merged(source.mail, Self.merged([], mail, choosing: vouched)) : Self.merged(source.mail, mail, choosing: vouched)
            source.mail = mail.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
        }
    }

    private static func merged<Item: Identifiable>(_ old: [Item], _ new: [Item], choosing: (Item, Item) -> Item = { $1 }) -> [Item] {
        Array(Dictionary((old + new).map { ($0.id, $0) }, uniquingKeysWith: choosing).values)
    }

    /// Every charge once, even when a bank feed and an old export both have it.
    var charges: [Charge] {
        var result = sources.filter { $0.kind != .file }.flatMap(\.charges)
        var known = Dictionary(grouping: result.map { (charge: $0, slack: 3) }, by: \.charge.amount)
        var seen: Set<String> = []
        for file in sources where file.kind == .file {
            let new = file.charges.filter { charge in
                guard seen.insert(charge.id).inserted else { return false }
                let key = Descriptor(charge.descriptor).key
                return known[charge.amount]?.contains {
                    $0.charge.currency == charge.currency && abs($0.charge.day - charge.day) <= $0.slack && Self.isSameShop($0.charge, key) && Self.areTwoCards($0.charge, charge) == false
                } != true
            }
            result += new
            // The same account saved twice, as CSV and as OFX, agrees on the day.
            for charge in new { known[charge.amount, default: []].append((charge, 0)) }
        }
        return result
    }

    /// Two files that each name the end of a card number, and not the same one.
    private static func areTwoCards(_ one: Charge, _ other: Charge) -> Bool {
        let ends = [one, other].map(\.account).filter { $0.contains("•••• ") }.map { $0.suffix(4) }
        return ends.count == 2 && ends[0] != ends[1]
    }

    private static func isSameShop(_ charge: Charge, _ key: String) -> Bool {
        let names = [charge.descriptor, charge.memo].compactMap(\.self).map { Descriptor($0).key }
        return names.contains { $0.split(separator: " ").first == key.split(separator: " ").first }
    }

    // MARK: Finding

    /// Runs detection again. Fine for small changes; the app does the two halves
    /// separately so the slow one stays off the main thread.
    public mutating func refresh(today: Day = .today()) {
        apply(findings(today: today), today: today)
    }

    public func findings(today: Day = .today()) -> DetectionResult {
        Detector().detect(charges: charges, emails: sources.flatMap(\.mail), insights: insights, today: today)
    }

    /// Fits what detection found to the existing list, keeping every answer and
    /// correction the person has made.
    public mutating func apply(_ result: DetectionResult, today: Day = .today()) {
        skipped = result.skipped

        struct Match { let plan: Int, detection: Int, score: Int }
        var matches: [Match] = []
        for (planIndex, plan) in plans.enumerated() {
            let evidence = plan.evidence
            for (index, detection) in result.detections.enumerated() {
                let shared = evidence.isEmpty ? 0 : (detection.chargeIDs + detection.emailIDs).count(where: evidence.contains)
                var score = shared * 10
                if plan.detection?.id == detection.id { score += 5 }
                if Self.isSamePlan(plan.detection, detection) { score += 3 }
                if score > 0 { matches.append(Match(plan: planIndex, detection: index, score: score)) }
            }
        }
        matches.sort { ($0.score, $1.plan) > ($1.score, $0.plan) }
        var taken: Set<Int> = []
        var updated: Set<Int> = []
        func take(_ detection: Int, for plan: Int) {
            plans[plan].detection = Self.keepingTrial(result.detections[detection], of: plans[plan], on: today)
            taken.insert(detection)
            updated.insert(plan)
        }
        // What the person says they have may only have an old history so far. That
        // comes second: something running now is what they mean.
        let old = matches.filter { plans[$0.plan].hadBefore(result.detections[$0.detection]) }
        let isWaiting = plans.indices.map { index in plans[index].decision != .dismissed && (plans[index].isManual || plans[index].hadStopped || old.contains { $0.plan == index }) }
        for takesOld in [false, true] {
            for match in takesOld ? old : matches where !taken.contains(match.detection) && !updated.contains(match.plan) {
                if takesOld || plans[match.plan].hadBefore(result.detections[match.detection]) == false { take(match.detection, for: match.plan) }
            }
            let waiting = plans.indices.filter { isWaiting[$0] && updated.contains($0) == false }
            let found = result.detections.indices.filter { taken.contains($0) == false && (result.detections[$0].status == .ended) == takesOld }
            let (named, others) = (waiting.map { Contender(plans[$0], on: today) }, found.map { Contender(result.detections[$0]) })
            for (mine, other) in Contender.pairs(named, with: others) {
                // Their price goes with the monthly they saw next to it.
                if named[mine].agrees(with: others[other]) == false { plans[waiting[mine]].edits.cadence = plans[waiting[mine]].cadence }
                take(found[other], for: waiting[mine])
            }
        }
        // What nobody touched goes when its evidence does.
        plans = plans.enumerated().filter { updated.contains($0.offset) || $0.element.isTouched }.map(\.element)
        plans += result.detections.enumerated().filter { taken.contains($0.offset) == false }.map { Plan(detection: $0.element, added: today) }
    }

    /// The emails still give a trial's first end date. Without a new payment, one
    /// the person has moved lasts until the date they gave.
    private static func keepingTrial(_ new: Detection, of plan: Plan, on today: Day) -> Detection {
        guard let old = plan.detection, old.status == .trial, new.status == .active, let end = plan.edits.nextDay, end >= today,
              Set(new.chargeIDs + new.unbilledIDs).isSubset(of: old.chargeIDs + old.unbilledIDs) else { return new }
        var kept = new
        (kept.status, kept.nextDay) = (.trial, old.nextDay)
        return kept
    }

    /// The same plan read from somewhere else. A bank feed that takes over from
    /// a file, or a bank connected a second time, gives every charge a new id
    /// and sometimes a day's difference.
    private static func isSamePlan(_ old: Detection?, _ new: Detection) -> Bool {
        guard let old, old.merchantKey == new.merchantKey, old.currency == new.currency, old.cadence == new.cadence else { return false }
        guard new.amount >= old.amount * Decimal(string: "0.75")!, new.amount <= old.amount * Decimal(string: "1.25")! else { return false }
        let (first, last) = (min(old.lastDay, new.lastDay), max(old.lastDay, new.lastDay))
        return last - first <= 4 || abs(old.cadence.upcoming(after: first, onOrAfter: last.adding(days: -4), anchor: old.billingDay) - last) <= 4
    }

    // MARK: Decisions

    public mutating func add(_ plan: Plan) {
        plans.append(plan)
    }

    /// Adds what the person picked by name. When Tally is asking about it, was told no, or
    /// thinks it has ended, that one comes back: a second copy would count twice.
    public mutating func add(picked new: [Plan], today: Day = .today()) {
        let (named, others) = (new.map { Contender($0, on: today) }, plans.map { Contender($0, on: today) })
        let same = Contender.pairs(named, with: others)
        for (index, pick) in new.enumerated() {
            guard let old = same[index] else { add(pick); continue }
            var plan = plans[old]
            (plan.decision, plan.saidOn, plan.edits.endedOn, plan.edits.cancelledOn) = (.kept, today, nil, nil)
            // Their own name for it, or they would look for it in vain.
            if named[index].likeness(to: others[old]) != .same { plan.edits.name = pick.name }
            if let amount = pick.edits.amount {
                (plan.edits.amount, plan.edits.amountSetOn, plan.edits.currency) = (amount, today, pick.edits.currency)
                if named[index].agrees(with: others[old]) != true { plan.edits.cadence = pick.cadence }
            }
            if let cadence = pick.edits.cadence { plan.edits.cadence = cadence }
            if let day = pick.edits.nextDay { plan.edits.nextDay = day }
            plans[old] = plan
        }
    }

    /// The known services on the list now.
    public func currentServices(on today: Day) -> Set<String> {
        Set(plans.filter { $0.isCurrent(on: today) }.flatMap(\.identities).compactMap(\.service))
    }

    /// Whether what someone calls this is on the list now.
    public func hasCurrent(named name: String, on today: Day) -> Bool {
        let named = Identity(typed: name)
        return plans.contains { $0.isCurrent(on: today) && $0.identities.contains { named.likeness(to: $0) == .same } }
    }

    public mutating func update(_ id: UUID, _ change: (inout Plan) -> Void) {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return }
        change(&plans[index])
    }

    /// Something typed in by hand is simply deleted. Something Tally found is
    /// remembered as dismissed, or the next update would bring it back.
    public mutating func remove(_ id: UUID) {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return }
        if plans[index].isManual { plans.remove(at: index) } else { plans[index].decision = .dismissed }
    }

    /// Takes back `remove`. New charges may have come in since, so only what
    /// the person had said is put back. Does nothing if it's back already, so
    /// undoing twice can't lose an edit made in between.
    public mutating func restore(_ plan: Plan, today: Day = .today()) {
        let untouched = plans.indices.filter { plans[$0].isTouched == false && plans[$0].isManual == false }
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            guard plans[index].decision == .dismissed else { return }
            (plans[index].decision, plans[index].edits) = (plan.decision, plan.edits)
        } else if let index = Contender.pairs([Contender(plan, on: today)], with: untouched.map { Contender(plans[$0], on: today) })[0] {
            // Typed in, and the bank or mail has turned up the same one since.
            var plan = plan
            plan.detection = plans[untouched[index]].detection
            plans[untouched[index]] = plan
        } else {
            plans.append(plan)
        }
    }

    /// "This is a subscription" for something Tally had left out. Look for
    /// subscriptions again after this, then call `keep`.
    public mutating func answer(_ item: Skipped) {
        insights[item.merchantKey] = MerchantInsight(name: item.name, category: "Other", isSubscription: true, confidence: 1)
    }

    /// What was left out and hasn't been put in the list since.
    public var leftOut: [Skipped] {
        skipped.filter { isInList($0) == false }
    }

    private func isInList(_ item: Skipped) -> Bool {
        plans.contains { $0.isManual && ($0.keptFrom == item.id || $0.name == item.name && $0.currency == item.currency) }
    }

    /// Puts it in the list, whether or not a schedule was found for it.
    /// Returns the plan it became.
    @discardableResult
    public mutating func keep(_ item: Skipped, today: Day = .today()) -> UUID? {
        let evidence = Set(item.chargeIDs)
        if let index = plans.firstIndex(where: { $0.evidence.isDisjoint(with: evidence) == false }) {
            plans[index].decision = .kept
            return plans[index].id
        } else if isInList(item) == false, let last = charges.filter({ evidence.contains($0.id) }).max(by: { $0.day < $1.day }) {
            // No schedule to find, so start from the latest charge.
            var plan = Plan(
                name: item.name, amount: last.amount, currency: last.currency, cadence: .monthly,
                nextDay: Cadence.monthly.upcoming(after: last.day, onOrAfter: today), category: "Other", added: today
            )
            plan.keptFrom = item.id
            plans.append(plan)
            return plan.id
        }
        return nil
    }

    /// Businesses the catalog doesn't know and nobody has looked up yet.
    /// `includingGuesses` adds the ones only the small on-device model has seen.
    /// Only names from bank lines, since one from an email could hold anything
    /// the sender wrote.
    public func unknownMerchants(on today: Day = .today(), includingGuesses: Bool = false) -> [(key: String, name: String)] {
        let candidates = plans.filter { $0.decision != .dismissed && $0.serviceID == nil && $0.status(on: today) != .ended }
            .sorted { $0.isQuestion(on: today) && $1.isQuestion(on: today) == false }
            .compactMap { plan in plan.detection.flatMap { found in found.bankName.map { (key: found.merchantKey, name: $0) } } }
        var seen = Set(insights.filter { includingGuesses == false || $0.value.confidence > 0 }.keys)
        return candidates.filter { $0.key.isEmpty == false && seen.insert($0.key).inserted }
    }

    /// Files answers. Call `findings` and `apply` afterwards to use them.
    public mutating func file(_ answers: [String: MerchantInsight]) {
        insights.merge(answers) { _, new in new }
    }
}
