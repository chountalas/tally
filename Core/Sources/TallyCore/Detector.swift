import Foundation

/// A business that charges repeatedly but is not a subscription, kept so the
/// app can show what was left out and why.
public struct Skipped: Sendable, Equatable, Identifiable, Codable {
    public var id: String { merchantKey + currency }
    /// What `MerchantInsight` answers are filed under.
    public let merchantKey: String
    public let name: String
    public let currency: String
    public let chargeCount: Int
    public let reason: String
    public let chargeIDs: [String]
}

public struct DetectionResult: Sendable, Equatable {
    public var detections: [Detection]
    public var skipped: [Skipped]
}

/// Outside knowledge about a business the catalog has never heard of.
public struct MerchantInsight: Sendable, Equatable, Codable {
    public let name: String
    public let category: String
    public let isSubscription: Bool
    /// 0…1. Zero says nothing about whether it is a subscription, only what
    /// the business is called and what kind it is.
    public let confidence: Double

    public init(name: String, category: String, isSubscription: Bool, confidence: Double) {
        self.name = name
        self.category = category
        self.isSubscription = isSubscription
        self.confidence = confidence
    }

    /// "The Coup" for `Thecoup`: better spacing and capitals, same letters.
    func isTidierSpelling(of other: String) -> Bool {
        func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        return letters(name) == letters(other) && name != name.uppercased()
    }
}

/// Finds subscriptions in bank charges and billing emails together.
///
/// Bank lines are complete but cryptic; emails are precise but patchy. Each
/// fills the other's gaps: an Apple receipt names the `APPLE.COM/BILL` charge
/// of the same amount, and the bank proves a plan is still being paid.
public struct Detector: Sendable {
    let catalog: ServiceCatalog

    public init(catalog: ServiceCatalog = .standard) {
        self.catalog = catalog
    }

    public func detect(
        charges: [Charge],
        emails: [BillingEvent] = [],
        insights: [String: MerchantInsight] = [:],
        today: Day = .today()
    ) -> DetectionResult {
        let outgoing = charges.filter { $0.amount > 0 }
        // A date in the future would let one email outrank everything real.
        let emails = emails.filter { $0.day <= today.adding(days: 1) }
        let groups = Grouper(catalog: catalog).groups(charges: outgoing, emails: emails)
        let coverage = Dictionary(charges.map { ($0.account, $0.day) }, uniquingKeysWith: max)
        var result = DetectionResult(detections: [], skipped: [])
        for group in groups {
            let judge = Judge(group: group, insight: insights[group.key], coverage: coverage, today: today)
            let detections = judge.detections()
            result.detections += detections
            let used = Set(detections.flatMap(\.chargeIDs))
            if detections.isEmpty, group.charges.count >= 3, let reason = judge.skipReason() {
                result.skipped.append(Skipped(
                    merchantKey: group.key,
                    name: group.name,
                    currency: group.currency,
                    chargeCount: group.charges.count,
                    reason: reason,
                    chargeIDs: group.charges.map(\.id).filter { used.contains($0) == false }
                ))
            }
        }
        result.detections.sort { ($0.nextDay ?? $0.lastDay, $0.name) < ($1.nextDay ?? $1.lastDay, $1.name) }
        result.skipped.sort { $0.chargeCount > $1.chargeCount }
        return result
    }
}

// MARK: - Grouping

/// Everything known about one business in one currency.
struct Group {
    let key: String
    let name: String
    let service: Service?
    let currency: String
    var charges: [Charge]
    var emails: [BillingEvent]
    /// Emails whose sender can't be tied to this business. Worth a question at
    /// most, since anyone can send a fake renewal notice.
    var unverifiedEmails: [BillingEvent] = []
    var descriptors: [Descriptor]
    /// `APPLE.COM/BILL` with nothing to say which app.
    let isOpaque: Bool
}

private struct Grouper {
    let catalog: ServiceCatalog

    private struct Identity {
        let key: String
        let name: String
        let service: Service?
        let isOpaque: Bool
    }

    func groups(charges: [Charge], emails: [BillingEvent]) -> [Group] {
        var descriptors: [String: Descriptor] = [:]
        let text = { (charge: Charge) in charge.descriptor + "\n" + (charge.memo ?? "") }
        for charge in charges where descriptors[text(charge)] == nil {
            descriptors[text(charge)] = Descriptor(charge.descriptor, memo: charge.memo)
        }
        var groups: [String: Group] = [:]
        let receipts = ReceiptIndex(emails: emails.filter(\.isSenderVerified))

        var identified: [(charge: Charge, descriptor: Descriptor, identity: Identity)] = []
        var named: [String: [(day: Day, identity: Identity)]] = [:]
        for charge in charges {
            let descriptor = descriptors[text(charge)] ?? Descriptor(charge.descriptor)
            var identity = identity(of: descriptor)
            if identity.service == nil || identity.service?.kind == .mixed || identity.isOpaque,
               let receipt = receipts.match(charge, descriptor: descriptor, isOpaque: identity.isOpaque) {
                if identity.isOpaque {
                    named["\(identity.key) \(charge.amount) \(charge.currency)", default: []].append((charge.day, self.identity(of: receipt)))
                }
                identity = self.identity(of: receipt)
            }
            identified.append((charge, descriptor, identity))
        }

        for (charge, descriptor, original) in identified {
            var identity = original
            if identity.isOpaque, let siblings = named["\(identity.key) \(charge.amount) \(charge.currency)"] {
                // One receipt names the whole run: same price, same day of the
                // month. Two apps that both fit leave the charge unnamed.
                let fits = siblings.filter { Self.isWholeMonthsApart($0.day, charge.day) }
                if let only = fits.first, Set(fits.map(\.identity.key)).count == 1 { identity = only.identity }
            }
            groups[identity.key + charge.currency, default: Group(
                key: identity.key, name: identity.name, service: identity.service, currency: charge.currency,
                charges: [], emails: [], descriptors: [], isOpaque: identity.isOpaque
            )].charges.append(charge)
            groups[identity.key + charge.currency]?.descriptors.append(descriptor)
        }

        for email in emails.filter({ $0.currency != nil }) + emails.filter({ $0.currency == nil }) {
            let identity = identity(of: email)
            // A cancellation rarely states a currency. File it with the plan,
            // unless that means guessing which of two plans it ends.
            let billed = groups.values.filter { $0.key == identity.key }.map(\.currency)
            guard email.currency != nil || billed.count <= 1 else { continue }
            let currency = email.currency ?? billed.first ?? "USD"
            var group = groups[identity.key + currency] ?? Group(
                key: identity.key, name: identity.name, service: identity.service, currency: currency,
                charges: [], emails: [], descriptors: [], isOpaque: false
            )
            if email.isSenderVerified { group.emails.append(email) } else { group.unverifiedEmails.append(email) }
            groups[identity.key + currency] = group
        }
        for (key, group) in groups where group.unverifiedEmails.isEmpty == false {
            // Money that left the account on cue vouches for the email.
            let isVouched = { (email: BillingEvent) in
                email.amount.map { amount in group.charges.contains { $0.amount == amount && abs($0.day - email.day) <= 6 } } ?? false
            }
            groups[key]?.emails += group.unverifiedEmails.filter(isVouched)
            groups[key]?.unverifiedEmails.removeAll(where: isVouched)
        }
        return groups.values.sorted { $0.key + $0.currency < $1.key + $1.currency }
    }

    private static func isWholeMonthsApart(_ first: Day, _ second: Day) -> Bool {
        let months = Int((Double(second - first) / 30.44).rounded())
        return abs(first.adding(months: months) - second) <= 3
    }

    private func identity(of descriptor: Descriptor) -> Identity {
        if let service = catalog.service(matching: descriptor) {
            return Identity(
                key: service.isGeneric ? "\(service.id):\(descriptor.key)" : service.id,
                name: service.isGeneric ? descriptor.name : service.name,
                service: service,
                isOpaque: false
            )
        }
        switch descriptor.processor {
        case .apple: return Identity(key: "apple-bill", name: "Apple subscription", service: nil, isOpaque: true)
        case .google where ["GOOGLE", "PLAY", "SERVICES", "GOOGLE PLAY"].contains(descriptor.name.uppercased()):
            return Identity(key: "google-play", name: "Google Play subscription", service: nil, isOpaque: true)
        default: return Identity(key: descriptor.key, name: descriptor.name, service: nil, isOpaque: descriptor.key.isEmpty)
        }
    }

    private func identity(of email: BillingEvent) -> Identity {
        if let service = email.serviceID.flatMap(catalog.service(id:)) {
            return Identity(key: service.id, name: service.name, service: service, isOpaque: false)
        }
        let descriptor = Descriptor(email.merchant)
        // A local gym's emails belong with its bank charges.
        if let service = catalog.service(matching: descriptor), service.isGeneric, service.kind != .spending { return self.identity(of: descriptor) }
        return Identity(key: descriptor.key, name: email.merchant, service: nil, isOpaque: false)
    }
}

/// Matches bank charges to the receipt that explains them.
private struct ReceiptIndex {
    private let byAmount: [Decimal: [BillingEvent]]

    init(emails: [BillingEvent]) {
        let receipts = emails.filter { ($0.kind == .charge || $0.kind == .started || $0.kind == .renewalNotice) && $0.amount != nil }
        byAmount = Dictionary(grouping: receipts) { $0.amount ?? 0 }
    }

    func match(_ charge: Charge, descriptor: Descriptor, isOpaque: Bool) -> BillingEvent? {
        let candidates = (byAmount[charge.amount] ?? []).filter { email in
            let due = email.kind == .renewalNotice ? email.effectiveDay ?? email.day : email.day
            return (-3...6).contains(charge.day - due) && (email.currency ?? charge.currency) == charge.currency
        }
        if isOpaque || descriptor.processor == .paypal { return candidates.count == 1 ? candidates[0] : nil }
        let words = Set(descriptor.key.split(separator: " "))
        return candidates.first { email in
            Descriptor(email.merchant).key.split(separator: " ").contains { $0.count > 2 && words.contains($0) }
        }
    }
}
