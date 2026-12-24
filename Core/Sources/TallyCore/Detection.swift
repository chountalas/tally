import Foundation

/// Something Tally believes repeats, with the evidence behind it.
public struct Detection: Sendable, Identifiable, Equatable, Codable {
    public enum Verdict: String, Sendable, Codable {
        /// Confident enough to add without asking.
        case subscription
        /// Worth one yes-or-no question.
        case unsure
        /// A regular household bill, listed apart from subscriptions.
        case bill
    }

    public enum Status: String, Sendable, Codable {
        case active
        case trial
        /// Paid up but will not renew.
        case ending
        case ended
    }

    public struct PriceChange: Sendable, Equatable, Codable {
        public let old: Decimal
        public let new: Decimal
        public let day: Day

        public init(old: Decimal, new: Decimal, day: Day) {
            self.old = old
            self.new = new
            self.day = day
        }
    }

    /// Stable across scans, so a person's decisions stick to the right plan.
    public var id: String
    public var name: String
    public var plan: String?
    public var serviceID: String?
    public var category: String
    public var verdict: Verdict
    public var status: Status
    public var confidence: Double
    /// Short, plain statements of why. Shown to the person as is.
    public var reasons: [String]
    /// Zero when an email proves the plan but never states its price.
    public var amount: Decimal
    /// The amount changes from bill to bill.
    public var isVariable: Bool
    public var currency: String
    public var cadence: Cadence
    /// The day of the month it bills on, when enough charges show one. The 31st
    /// stays the 31st even after a charge in February.
    public var billingDay: Int?
    public var firstDay: Day
    public var lastDay: Day
    /// Next charge, or the last day of access when the plan is ending.
    public var nextDay: Day?
    public var priceChange: PriceChange?
    public var chargeIDs: [String]
    public var emailIDs: [String]
    public var manageURL: URL?

    public var isPriceKnown: Bool { amount > 0 }

    /// What `MerchantInsight` answers are filed under.
    public var merchantKey: String { String(id.prefix { $0 != "|" }) }
}
