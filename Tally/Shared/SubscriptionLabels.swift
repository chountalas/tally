import SwiftUI

// MARK: - Subscription view conveniences
//
// Tally-prefixed to avoid colliding with existing `extension Subscription`.

extension Subscription {
    var tallyName: String { displayName.isEmpty ? canonicalName : displayName }

    var tallyMonthly: Decimal { normalizedMonthlyAmount }

    var tallyIsYearly: Bool { cadence == .annual }

    var tallyPriceWentUp: Bool { (priceChangePercent ?? 0) > 0.05 }

    var tallyCategory: String {
        let trimmed = (serviceCategory ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Other" : trimmed
    }

}

extension SubscriptionCadence {
    var tallyBillingUnit: String {
        switch self {
        case .weekly: "week"
        case .biweekly: "2 weeks"
        case .monthly, .unknown: "month"
        case .quarterly: "quarter"
        case .semiannual: "6 months"
        case .annual: "year"
        }
    }

    var tallyBillingSummary: String {
        switch self {
        case .weekly: "Every week"
        case .biweekly: "Every 2 weeks"
        case .monthly, .unknown: "Every month"
        case .quarterly: "Every 3 months"
        case .semiannual: "Every 6 months"
        case .annual: "Once a year"
        }
    }

    var tallyBillingPhrase: String {
        switch self {
        case .weekly: "a week"
        case .biweekly: "every 2 weeks"
        case .monthly, .unknown: "every month"
        case .quarterly: "every 3 months"
        case .semiannual: "every 6 months"
        case .annual: "a year"
        }
    }

    var tallyPlanLabel: String {
        switch self {
        case .weekly: "Weekly"
        case .biweekly: "Biweekly"
        case .monthly, .unknown: "Monthly"
        case .quarterly: "Quarterly"
        case .semiannual: "Semiannual"
        case .annual: "Yearly"
        }
    }

}
