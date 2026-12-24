import Foundation
import TallyCore

/// Somewhere Tally looks for subscriptions, with everything it found there.
/// Removing a source removes its data with it.
public struct Source: Identifiable, Codable, Sendable, Equatable {
    public enum Kind: Codable, Sendable, Equatable {
        case mail(host: String, address: String)
        case bank
        case file
    }

    public let id: UUID
    public let kind: Kind
    public var name: String
    public let added: Day
    public var lastChecked: Date?
    /// The last day a bank has answered for in full. The next update starts
    /// from here, so a day it left out is asked for again.
    public var completeThrough: Day?
    /// Why the last update failed, or what the bank wants the person to know.
    public var problem: String?
    public var accounts: [String] = []
    public internal(set) var charges: [Charge] = []
    public internal(set) var mail: [BillingEvent] = []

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

        public init() {}
    }

    static let currentVersion = 1

    var version = Library.currentVersion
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

    public mutating func removeSource(_ id: UUID, today: Day = .today()) {
        sources.removeAll { $0.id == id }
        refresh(today: today)
    }

    public mutating func updateSource(_ id: UUID, _ change: (inout Source) -> Void) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        change(&sources[index])
    }

    /// Files new data under its source. Seeing the same item twice is normal,
    /// since every update looks back a few days.
    public mutating func record(charges: [Charge] = [], mail: [BillingEvent] = [], from id: UUID, today: Day = .today()) {
        updateSource(id) { source in
            source.charges = Self.merged(source.charges, charges).sorted { ($0.day, $0.id) < ($1.day, $1.id) }
            source.mail = Self.merged(source.mail, mail).sorted { ($0.day, $0.id) < ($1.day, $1.id) }
        }
        refresh(today: today)
    }

    private static func merged<Item: Identifiable>(_ old: [Item], _ new: [Item]) -> [Item] {
        var byID = Dictionary(old.map { ($0.id, $0) }) { _, last in last }
        for item in new { byID[item.id] = item }
        return Array(byID.values)
    }

    /// Every charge once, even when a bank feed and an old export both have it.
    var charges: [Charge] {
        let feed = sources.filter { $0.kind != .file }.flatMap(\.charges)
        let known = Dictionary(grouping: feed, by: \.amount)
        var seen: Set<String> = []
        let filed = sources.filter { $0.kind == .file }.flatMap(\.charges).filter { charge in
            guard seen.insert(charge.id).inserted else { return false }
            let key = Descriptor(charge.descriptor).key
            return known[charge.amount]?.contains { $0.currency == charge.currency && abs($0.day - charge.day) <= 3 && Self.isSameShop($0, key) } != true
        }
        return feed + filed
    }

    private static func isSameShop(_ charge: Charge, _ key: String) -> Bool {
        let names = [charge.descriptor, charge.memo].compactMap(\.self).map { Descriptor($0).key }
        return names.contains { $0.split(separator: " ").first == key.split(separator: " ").first }
    }

    // MARK: Finding

    /// Runs detection again and fits the results to the existing list, keeping
    /// every answer and correction the person has made.
    public mutating func refresh(today: Day = .today()) {
        let result = Detector().detect(charges: charges, emails: sources.flatMap(\.mail), insights: insights, today: today)
        skipped = result.skipped

        struct Match { let plan: Int, detection: Int, score: Int }
        var matches: [Match] = []
        for (planIndex, plan) in plans.enumerated() {
            let evidence = plan.evidence
            for (index, detection) in result.detections.enumerated() {
                let shared = evidence.isEmpty ? 0 : (detection.chargeIDs + detection.emailIDs).count(where: evidence.contains)
                var score = shared * 10
                if plan.detection?.id == detection.id { score += 5 }
                if plan.isManual ? Self.isSamePlan(plan, detection) : Self.isSamePlan(plan.detection, detection) { score += 3 }
                if score > 0 { matches.append(Match(plan: planIndex, detection: index, score: score)) }
            }
        }
        var taken: Set<Int> = []
        var updated: Set<Int> = []
        for match in matches.sorted(by: { ($0.score, $1.plan) > ($1.score, $0.plan) }) where !taken.contains(match.detection) && !updated.contains(match.plan) {
            plans[match.plan].detection = Self.keepingTrial(result.detections[match.detection], of: plans[match.plan], on: today)
            taken.insert(match.detection)
            updated.insert(match.plan)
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

    /// A plan typed in by hand that the bank or mail now confirms.
    private static func isSamePlan(_ plan: Plan, _ detection: Detection) -> Bool {
        guard plan.currency == detection.currency else { return false }
        let service = ServiceCatalog.standard.service(named: plan.name)?.id
        guard service.map({ $0 == detection.serviceID }) ?? (Descriptor(plan.name).key == Descriptor(detection.name).key) else { return false }
        guard let amount = plan.amount, detection.isPriceKnown else { return true }
        let (mine, theirs) = (NSDecimalNumber(decimal: amount).doubleValue, NSDecimalNumber(decimal: detection.amount).doubleValue)
        return abs(mine - theirs) <= max(1, mine * 0.15)
    }

    // MARK: Decisions

    public mutating func add(_ plan: Plan, today: Day = .today()) {
        plans.append(plan)
        refresh(today: today)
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

    /// "This is a subscription" for something Tally had left out.
    public mutating func keepSkipped(_ item: Skipped, today: Day = .today()) {
        insights[item.merchantKey] = MerchantInsight(name: item.name, category: "Other", isSubscription: true, confidence: 1)
        refresh(today: today)
        let evidence = Set(item.chargeIDs)
        if let index = plans.firstIndex(where: { $0.evidence.isDisjoint(with: evidence) == false }) {
            plans[index].decision = .kept
        } else if let last = charges.filter({ evidence.contains($0.id) }).max(by: { $0.day < $1.day }) {
            // No schedule to find, so start from the latest charge.
            plans.append(Plan(
                name: item.name, amount: last.amount, currency: last.currency, cadence: .monthly,
                nextDay: Cadence.monthly.upcoming(after: last.day, onOrAfter: today), category: "Other", added: today
            ))
        }
    }

    /// Businesses worth asking a model about: Tally is unsure, or left them out
    /// with a regular rhythm, and nobody has answered yet. Only names from bank
    /// lines, since one from an email could hold anything the sender wrote.
    public func unknownMerchants(on today: Day = .today()) -> [(key: String, name: String)] {
        let questions = plans.filter { $0.isQuestion(on: today) && $0.serviceID == nil }.compactMap { plan in
            plan.detection.flatMap { detection in detection.bankName.map { (key: detection.merchantKey, name: $0) } }
        }
        var seen = Set(insights.keys)
        return questions.filter { $0.key.isEmpty == false && seen.insert($0.key).inserted }
    }

    public mutating func learn(_ answers: [String: MerchantInsight], today: Day = .today()) {
        insights.merge(answers) { _, new in new }
        refresh(today: today)
    }
}
