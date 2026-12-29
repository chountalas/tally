import Foundation
import TallyCore

/// One subscription or bill in the person's list: what Tally found, plus
/// whatever the person decided or corrected. Their word always wins.
public struct Plan: Identifiable, Codable, Sendable, Equatable {
    public enum Decision: String, Codable, Sendable {
        /// Tally's own call. Unsure ones wait for an answer.
        case automatic
        case kept
        /// "Not a subscription." Remembered so it never comes back.
        case dismissed
    }

    public struct Edits: Codable, Sendable, Equatable {
        public var name: String?
        public var category: String?
        public var amount: Decimal?
        /// When the price was typed in. A price change seen later replaces it.
        public var amountSetOn: Day?
        public var currency: String?
        public var cadence: Cadence?
        public var nextDay: Day?
        public var isBill: Bool?
        public var notes = ""
        /// Days before a charge to send a reminder. `nil` follows the app setting.
        public var reminderDays: Int?
        /// The last day of a plan the person says they cancelled.
        public var endedOn: Day?
        /// The day they said so, when that was before the charge due on `endedOn`.
        public var cancelledOn: Day?
        /// Tally thought this had stopped and the person said it hasn't.
        public var isStillRunning = false

        public init() {}
    }

    public let id: UUID
    public internal(set) var detection: Detection?
    public var edits: Edits
    public var decision: Decision
    public let added: Day
    /// The `Skipped.id` it was put in the list from. A new name must not make
    /// Tally offer it again.
    var keptFrom: String?
    /// The service itself, when the person picked it or typed one of its names. It stays when they call it something else.
    var service: String?
    /// The day the person said they have it.
    var saidOn: Day?

    init(detection: Detection, added: Day) {
        id = UUID()
        self.detection = detection
        edits = Edits()
        decision = .automatic
        self.added = added
    }

    /// Something the person adds by hand. What they don't know stays open, for a charge
    /// or an email to fill in later. A currency says nothing without a price.
    public init(name: String, amount: Decimal?, currency: String, cadence: Cadence?, nextDay: Day?, category: String? = nil, isBill: Bool? = nil, added: Day) {
        id = UUID()
        detection = nil
        edits = Edits()
        decision = .kept
        self.added = added
        edits.name = name
        edits.amount = amount
        edits.amountSetOn = amount == nil ? nil : added
        edits.currency = amount == nil ? nil : currency
        edits.cadence = cadence
        edits.nextDay = nextDay
        edits.category = category
        edits.isBill = isBill
        service = ServiceCatalog.standard.service(exactly: name)?.id
        saidOn = added
    }

    // MARK: What to show

    public var name: String { edits.name ?? detection?.name ?? "Untitled" }
    public var category: String { edits.category ?? detection?.category ?? known?.category ?? "Other" }
    public var currency: String { edits.currency ?? detection?.currency ?? Locale.current.currency?.identifier ?? "USD" }
    public var cadence: Cadence { edits.cadence ?? detection?.cadence ?? .monthly }
    public var isBill: Bool { edits.isBill ?? detection.map { $0.verdict == .bill } ?? (known?.kind == .bill) }
    public var serviceID: String? { detection?.serviceID }
    /// Whose logo and colour to show: the service on the statement, or the one a person's own name for it means.
    public var brandID: String? { serviceID ?? service ?? edits.name.flatMap { ServiceCatalog.standard.service(typed: $0)?.id } }
    /// What the catalog says about one nothing was found for yet.
    private var known: Service? {
        let known = service.flatMap { ServiceCatalog.standard.service(id: $0) } ?? ServiceCatalog.standard.service(typed: name)
        return known?.kind == .spending ? nil : known
    }
    /// Who it is with: what the statement says, and what the person calls it.
    var identities: [Identity] {
        guard let detection else { return [Identity(typed: name, service: service)] }
        return [Identity(detection)] + (edits.name.map { [Identity(typed: $0, service: service)] } ?? [])
    }
    /// One typed in by hand gets the link its name is known by.
    public var manageURL: URL? {
        guard let detection else { return known?.manageURL }
        return detection.manageURL
    }
    public var isManual: Bool { detection == nil }

    /// `nil` when no source ever stated a price.
    public var amount: Decimal? {
        if let edited = edits.amount {
            guard let detection, let change = detection.priceChange, let setOn = edits.amountSetOn, change.day > setOn else { return edited }
            // An announced price counts from the day it is charged. Tax can bring
            // the old price closer to the new one before then.
            guard detection.lastDay >= change.day || detection.amount == change.new else { return edited }
            return abs(detection.amount - change.new) < abs(detection.amount - change.old) ? detection.amount : edited
        }
        return detection.flatMap { $0.isPriceKnown ? $0.amount : nil }
    }

    public var monthlyAmount: Decimal { cadence.monthlyAmount(of: amount ?? 0) }
    public var yearlyAmount: Decimal { cadence.yearlyAmount(of: amount ?? 0) }

    public func status(on today: Day) -> Detection.Status {
        if let ended = edits.endedOn { return ended < today ? .ended : .ending }
        guard let detection, hadStopped == false else { return .active }
        // A saved trial or last day passes even when nothing new comes in.
        if edits.isStillRunning, [.ending, .ended].contains(detection.status) { return .active }
        let ends = detection.status == .trial ? trialEnd(on: today) : detection.nextDay
        guard let day = ends, day < today else { return detection.status }
        return switch detection.status {
        case .trial: .active
        case .ending: .ended
        case .active, .ended: detection.status
        }
    }

    /// It was over before the person said they have it. They must pay in a way Tally
    /// hasn't seen, so when it charges next is unknown too.
    var hadStopped: Bool { detection.map(hadBefore) ?? false }

    func hadBefore(_ detection: Detection) -> Bool {
        guard let saidOn else { return false }
        let last = switch detection.status {
        case .active, .trial: nil as Day?
        case .ending: detection.nextDay
        case .ended: detection.endedOn ?? detection.cadence.next(after: detection.lastDay, anchor: detection.billingDay)
        }
        return last.map { $0 < saidOn } ?? false
    }

    /// The last charge or notice that still says something about the next one.
    private var lastKnownDay: Day? { hadStopped ? nil : detection?.nextDay ?? detection?.lastDay }

    /// The person may know of an extension. A date they gave long ago was about
    /// something else.
    private func trialEnd(on today: Day) -> Day? {
        if let moved = edits.nextDay, moved >= today { moved } else { detection?.nextDay }
    }

    /// The next charge, or the last day of access when the plan is ending.
    public func nextDay(on today: Day) -> Day? {
        switch status(on: today) {
        case .ended: return nil
        case .ending: return edits.endedOn ?? detection?.nextDay
        case .trial: return trialEnd(on: today)
        case .active: break
        }
        guard let base = edits.nextDay ?? lastKnownDay else { return nil }
        // Keeps the date right between updates and for plans added by hand.
        return base >= today ? base : cadence.upcoming(after: base, onOrAfter: today, anchor: billingDay)
    }

    /// The day of the month it bills on. What is due on the 31st shows as the
    /// 28th in February, so a month's last day defers to the charge before it.
    var billingDay: Int? {
        guard cadence.months != nil, let base = edits.nextDay ?? lastKnownDay else { return nil }
        let day = base.components.day
        guard edits.nextDay == nil, let detection, base.adding(days: 1).components.day == 1 else { return day }
        return max(day, detection.billingDay ?? detection.lastDay.components.day)
    }

    /// "I cancelled this." Saying so about a question also answers it. `today` goes with
    /// a day that has a charge due, which then shouldn't come. On the day itself it may
    /// already have, without the bank showing it yet.
    public mutating func end(on day: Day, insteadOfChargeAsOf today: Day? = nil) {
        edits.endedOn = day
        edits.cancelledOn = today.flatMap { $0 < day ? $0 : nil }
        edits.isStillRunning = false
        if decision == .automatic { decision = .kept }
    }

    /// "I still have this", whoever thought it was over.
    public mutating func resume() {
        edits.endedOn = nil
        // Only against what Tally thinks now, so it still believes a cancellation email that comes later.
        edits.isStillRunning = detection.map { [.ending, .ended].contains($0.status) } ?? false
        if decision == .automatic { decision = .kept }
    }

    /// Waiting for a yes or no.
    public func isQuestion(on today: Day) -> Bool {
        decision == .automatic && detection?.verdict == .unsure && status(on: today) != .ended
    }

    /// Part of the person's list, as opposed to a question or a dismissal.
    public var isListed: Bool {
        switch decision {
        case .kept: true
        case .dismissed: false
        case .automatic: detection.map { $0.verdict != .unsure } ?? true
        }
    }

    /// In the list and not over, so adding it again would be a second copy.
    public func isCurrent(on today: Day) -> Bool {
        isListed && status(on: today) != .ended
    }

    /// Will take money again, so it belongs in the running total.
    public func isRunning(on today: Day) -> Bool {
        isListed && status(on: today) == .active
    }

    var evidence: Set<String> { Set((detection?.chargeIDs ?? []) + (detection?.emailIDs ?? [])) }

    /// Worth keeping even if its evidence goes away.
    var isTouched: Bool { decision != .automatic || edits != Edits() }
}
