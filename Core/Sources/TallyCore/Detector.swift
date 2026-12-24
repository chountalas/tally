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
        // Two connected mailboxes can hold the same message, and only one of
        // them may be able to vouch for its sender.
        let copies = Dictionary(emails.map { ($0.id, $0) }) { $0.isSenderVerified ? $0 : $1 }
        // A date in the future would let one email outrank everything real.
        let emails = copies.values.filter { $0.day <= today.adding(days: 1) }.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
        let groups = Grouper(catalog: catalog).groups(charges: outgoing, emails: emails)
        let coverage = Dictionary(charges.map { ($0.account, $0.day) }, uniquingKeysWith: max)
        var result = DetectionResult(detections: [], skipped: [])
        for group in groups {
            let judge = Judge(group: group, insight: insights[group.key], coverage: coverage, today: today)
            var detections = judge.detections()
            for index in detections.indices { detections[index].bankName = group.bankName }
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
    var charges: [Charge] = []
    var emails: [BillingEvent] = []
    /// Emails whose sender can't be tied to this business. Worth a question at
    /// most, since anyone can send a fake renewal notice.
    var unverifiedEmails: [BillingEvent] = []
    /// Email id to the charge that paid it.
    var paid: [String: String] = [:]
    /// Receipts for money no bank line shows.
    var unbilled: [BillingEvent] = []
    var descriptors: [Descriptor] = []
    /// Charges the bank itself calls recurring.
    var recurringIDs: Set<String> = []
    /// `APPLE.COM/BILL` with nothing to say which app.
    let isOpaque: Bool

    /// The business as a bank line names it, `nil` when only emails do.
    var bankName: String? { descriptors.first { $0.key == key && $0.name.isEmpty == false }?.name }

    init(_ identity: Identity, currency: String) {
        key = identity.key
        name = identity.name
        service = identity.service
        isOpaque = identity.isOpaque
        self.currency = currency
    }
}

private struct Grouper {
    let catalog: ServiceCatalog

    func groups(charges: [Charge], emails: [BillingEvent]) -> [Group] {
        var descriptors: [String: Descriptor] = [:]
        let lines = charges.map { charge in
            let text = charge.descriptor + "\n" + (charge.memo ?? "")
            let descriptor = descriptors[text] ?? Descriptor(charge.descriptor, memo: charge.memo)
            descriptors[text] = descriptor
            return PaymentMatcher.Line(charge: charge, descriptor: descriptor, identity: identity(of: descriptor))
        }
        let payments = PaymentMatcher(lines: lines, emails: emails, identify: identity(of:))

        var groups: [String: Group] = [:]
        for line in lines where payments.itemised.contains(line.charge.id) == false {
            let identity = payments.identities[line.charge.id] ?? line.identity
            groups[identity.key + line.charge.currency, default: Group(identity, currency: line.charge.currency)].charges.append(line.charge)
            groups[identity.key + line.charge.currency]?.descriptors.append(line.descriptor)
            if line.descriptor.saysRecurring { groups[identity.key + line.charge.currency]?.recurringIDs.insert(line.charge.id) }
        }

        for original in emails.filter({ $0.currency != nil }) + emails.filter({ $0.currency == nil }) {
            var email = original
            let identity = identity(of: email)
            let isBilledAsStated = email.currency.map { groups[identity.key + $0]?.charges.isEmpty == false } ?? false
            if isBilledAsStated == false, let billed = email.currency.flatMap({ payments.billedCurrency["\(identity.key)|\($0)"] }) {
                // A dollar price on a plan the bank bills in another currency.
                (email.currency, email.amount, email.oldAmount) = (billed, nil, nil)
            }
            // A cancellation rarely states a currency. File it with the plan,
            // unless that means guessing which of two plans it ends.
            let billed = groups.values.filter { $0.key == identity.key }.map(\.currency)
            guard email.currency != nil || billed.count <= 1 else { continue }
            let currency = email.currency ?? billed.first ?? "USD"
            var group = groups[identity.key + currency] ?? Group(identity, currency: currency)
            group.paid[email.id] = payments.paid[email.id]
            if email.isSenderVerified || group.paid[email.id] != nil { group.emails.append(email) } else { group.unverifiedEmails.append(email) }
            if payments.unbilled.contains(email.id), email.amount != nil { group.unbilled.append(email) }
            groups[identity.key + currency] = group
        }
        return groups.values.sorted { $0.key + $0.currency < $1.key + $1.currency }
    }

    /// A shop called Ring that nobody knows must never become the Ring that
    /// everybody does.
    private static func key(for service: Service) -> String { "service:\(service.id)" }

    private func identity(of descriptor: Descriptor) -> Identity {
        if let service = catalog.service(matching: descriptor) {
            return Identity(
                key: service.isGeneric ? "\(service.id):\(descriptor.key)" : Self.key(for: service),
                name: service.isGeneric ? descriptor.name : service.name,
                service: service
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
            return Identity(key: Self.key(for: service), name: service.name, service: service)
        }
        let descriptor = Descriptor(email.merchant)
        // A local gym's emails belong with its bank charges.
        if let service = catalog.service(matching: descriptor), service.isGeneric, service.kind != .spending { return self.identity(of: descriptor) }
        return Identity(key: descriptor.key, name: email.merchant, service: nil)
    }
}
