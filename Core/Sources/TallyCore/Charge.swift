import Foundation

/// Money leaving an account, as a bank reported it.
public struct Charge: Sendable, Identifiable, Equatable, Codable {
    public let id: String
    public let day: Day
    /// Positive when money left the account.
    public let amount: Decimal
    public let currency: String
    public let descriptor: String
    public let memo: String?
    /// The bank's own category, when the source has one.
    public let bankCategory: String?
    public let account: String

    public init(
        id: String,
        day: Day,
        amount: Decimal,
        currency: String = "USD",
        descriptor: String,
        memo: String? = nil,
        bankCategory: String? = nil,
        account: String = ""
    ) {
        self.id = id
        self.day = day
        self.amount = amount
        self.currency = currency
        self.descriptor = descriptor
        self.memo = memo
        self.bankCategory = bankCategory
        self.account = account
    }

    var value: Double { NSDecimalNumber(decimal: amount).doubleValue }
}
