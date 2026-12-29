import Foundation
import TallyCore

/// Who a subscription is with, as far as a name or a statement says.
struct Identity {
    /// Certain: on the statement, picked by its logo, or typed by one of the service's own names.
    let service: String?
    /// Otherwise, what the name makes it sound like. "Adobe Stock" is Adobe's, "Geico" is some insurance.
    let hint: Service?
    let name: String

    init(typed name: String, service: String? = nil) {
        self.name = name
        self.service = ServiceCatalog.standard.service(exactly: name)?.id ?? service
        hint = self.service == nil ? ServiceCatalog.standard.service(typed: name) : nil
    }

    init(_ detection: Detection) {
        name = detection.name
        let known = detection.serviceID.flatMap { ServiceCatalog.standard.service(id: $0) }
        (service, hint) = known?.isGeneric == false ? (known?.id, nil) : (nil, known)
    }

    /// From least to most alike.
    enum Likeness: Int {
        /// The same name, but only one of them is certain to be that service. Any shop can be called Bolt.
        case lookalike
        /// Something from the same company.
        case related
        /// Just "Insurance", which fits every insurance.
        case kind
        case same
    }

    func likeness(to other: Identity) -> Likeness? {
        if let service, let theirs = other.service { return service == theirs ? .same : nil }
        if let certain = service ?? other.service { return certain == (hint ?? other.hint)?.id ? .related : key == other.key ? .lookalike : nil }
        if key == other.key { return .same }
        let isPart = words.isEmpty == false && words.isSubset(of: other.words)
        if let hint, hint.isGeneric, hint.id == other.hint?.id { return words.isEmpty ? .kind : isPart ? .same : nil }
        return isPart ? .lookalike : nil
    }

    private var key: String { Descriptor(name).key }

    /// What sets the name apart from others of its kind.
    private var words: Set<String> {
        let plain = name.uppercased().filter { "'’".contains($0) == false }
        return Set(plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(Self.common)
    }

    private static let common = Set("""
    MY OUR THE A AND OF FOR MONTHLY YEARLY ANNUAL BILL PAYMENT PLAN MEMBERSHIP SUBSCRIPTION DUES FEE \
    INSURANCE CAR AUTO VEHICLE HOME HOUSE HOMEOWNERS RENTERS HEALTH LIFE PET DENTAL TRAVEL \
    GYM FITNESS YOGA PILATES CLIMBING CROSSFIT STUDIO CLUB CLASS CLASSES RENT MORTGAGE APARTMENT APARTMENTS CONDO HOA STRATA \
    LOAN LEASE STUDENT PERSONAL ELECTRIC ELECTRICITY POWER ENERGY HYDRO GAS WATER WASTE TRASH GARBAGE SEWER UTILITY UTILITIES \
    CHILDCARE DAYCARE CHILD CARE PRESCHOOL SCHOOL TUITION
    """.split(separator: " ").map(String.init))
}

/// A subscription up for comparison: one the person named, one on the list, or one just found.
/// This is the only place that decides whether two of them are the same.
struct Contender {
    let identities: [Identity]
    /// `nil` while nobody has said what it costs.
    let amount: Decimal?
    let currency: String
    let isOver: Bool
    /// Tally can't tell whether it's a subscription, and the person hasn't said so.
    let isUnsure: Bool
    /// Between two that fit equally well, the higher one goes first.
    let standing: Int

    init(_ plan: Plan, on today: Day) {
        (identities, amount, currency) = (plan.identities, plan.amount, plan.currency)
        isOver = plan.status(on: today) == .ended
        isUnsure = plan.detection?.verdict == .unsure && plan.decision != .kept
        standing = plan.isCurrent(on: today) ? 2 : plan.isQuestion(on: today) ? 1 : 0
    }

    init(_ detection: Detection) {
        (identities, currency) = ([Identity(detection)], detection.currency)
        amount = detection.isPriceKnown ? detection.amount : nil
        isOver = detection.status == .ended
        isUnsure = detection.verdict == .unsure
        standing = isUnsure ? 1 : 2
    }

    /// Finds each of `named` among `others`, best fit first. The keys count through `named`, the values through `others`.
    static func pairs(_ named: [Contender], with others: [Contender]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        // What still runs goes before what is over, also when the price isn't quite right.
        for isOver in [false, true] {
            var left = Set(others.indices.filter { others[$0].isOver == isOver })
            let open = named.indices.filter { result[$0] == nil }
            let fits = open.flatMap { mine in left.compactMap { other in named[mine].fit(others[other]).map { (mine: mine, other: other, fit: $0) } } }
            for pair in fits.sorted(by: { ($0.fit, $1.mine, $1.other) > ($1.fit, $0.mine, $0.other) }) where result[pair.mine] == nil && left.contains(pair.other) {
                result[pair.mine] = pair.other
                left.remove(pair.other)
            }
            // With one of each left, there is nothing else it could be.
            for mine in open where isOver == false && result[mine] == nil {
                let possible = left.filter { named[mine].couldBe(others[$0]) }
                guard let other = possible.first, possible.count == 1,
                      named.indices.filter({ result[$0] == nil && named[$0].couldBe(others[other]) }) == [mine] else { continue }
                result[mine] = other
                left.remove(other)
            }
        }
        return result
    }

    /// `nil` unless both prices are known.
    func agrees(with other: Contender) -> Bool? {
        guard let amount, let theirs = other.amount else { return nil }
        return currency == other.currency && abs(amount - theirs) <= max(1, amount * Decimal(string: "0.15")!)
    }

    func likeness(to other: Contender) -> Identity.Likeness? {
        identities.flatMap { mine in other.identities.compactMap { mine.likeness(to: $0) } }.max { $0.rawValue < $1.rawValue }
    }

    /// How sure it is that `other` is this one.
    private func fit(_ other: Contender) -> Int? {
        guard let likeness = likeness(to: other) else { return nil }
        let level: Int
        switch agrees(with: other) {
        case true?: level = likeness == .lookalike ? 1 : 3
        // An unsure one with a price may be a thing they sell: the ring, and not the membership.
        case nil where likeness == .same && (other.isUnsure && other.amount != nil && isKnownService) == false: level = 2
        default: return nil
        }
        return level * 10 + other.standing
    }

    /// Not enough to go by when there are others like it: "Insurance", or a price typed from memory.
    private func couldBe(_ other: Contender) -> Bool {
        switch likeness(to: other) {
        case .kind: agrees(with: other) != false
        // In another currency it is another payment, and those are never added up.
        case .same: agrees(with: other) == false && currency == other.currency && isKnownService && other.isUnsure == false
        default: false
        }
    }

    private var isKnownService: Bool { identities.contains { $0.service != nil } }
}
