import Foundation
import TallyCore

/// Who a subscription is with, as far as a name or a statement says.
struct Identity {
    /// Certain: on the statement, picked by its logo, or typed by one of the service's own names.
    let service: String?
    /// Otherwise, what the name makes it sound like. "Adobe Stock" is Adobe's, "Geico" is some insurance.
    let hint: Service?
    private let name: Name

    init(typed name: String, service: String? = nil) {
        self.name = Name(name)
        self.service = ServiceCatalog.standard.service(exactly: name)?.id ?? service
        hint = self.service == nil ? ServiceCatalog.standard.service(typed: name) : nil
    }

    init(_ detection: Detection) {
        name = Name(detection.name)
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
        if let certain = service ?? other.service { return certain == (hint ?? other.hint)?.id ? .related : name.key == other.name.key ? .lookalike : nil }
        if name.key == other.name.key { return .same }
        guard let hint, hint.isGeneric, hint.id == other.hint?.id else { return name.isPart(of: other.name) ? .lookalike : nil }
        if let company = name.company, let theirs = other.name.company { return company == theirs ? .same : nil }
        if name.words.isEmpty { return .kind }
        // The bank leaves words out, and so do people.
        return name.isPart(of: other.name) || other.name.isPart(of: name) ? .same : nil
    }

    func hasSameName(as other: Identity) -> Bool { service != nil && service == other.service || name.key == other.name.key }
}

private struct Name {
    let key: String
    /// "WASTE MANAGEMENT" for WM.COM, when Tally knows the company.
    let company: String?
    /// What sets the name apart from others of its kind.
    let words: Set<String>
    /// Any words in a row, written as one: a bank turns "Bright Horizons" into BRIGHTHORIZONS and SoCalGas into SO CAL GAS.
    private let runs: Set<String>
    /// The runs that have everything but common words.
    private let wholes: Set<String>

    init(_ text: String) {
        let all = text.uppercased().filter { "'’".contains($0) == false }.split { !$0.isLetter && !$0.isNumber }.prefix(12).map(String.init)
        key = Descriptor(text).key
        company = ServiceCatalog.standard.company(named: text)
        words = Set(all).subtracting(Self.common)
        let spans = all.indices.flatMap { start in (start..<all.count).map { all[start...$0] } }
        runs = Set(spans.map { $0.joined() })
        wholes = words.isEmpty ? [] : Set(spans.filter { [words] in words.isSubset(of: $0) }.map { $0.joined() })
    }

    /// Whether everything that sets this name apart is in the other one too.
    func isPart(of other: Name) -> Bool {
        words.isEmpty == false && (words.isSubset(of: other.words) || wholes.isDisjoint(with: other.runs) == false)
    }

    private static let common = Set("""
    MY OUR THE A AND OF FOR MONTHLY YEARLY ANNUAL BILL PAYMENT PLAN POLICY ACCOUNT MEMBERSHIP SUBSCRIPTION DUES FEE \
    INS CO COMPANY GROUP BILLING SERVICES \
    INSURANCE CAR AUTO VEHICLE HOME HOUSE HOMEOWNERS RENTERS HEALTH LIFE PET DENTAL TRAVEL \
    GYM FITNESS YOGA PILATES CLIMBING CROSSFIT STUDIO CLUB CLASS CLASSES RENT MORTGAGE APARTMENT APARTMENTS CONDO HOA STRATA \
    LOAN LOANS LN PMT LEASE STUDENT PERSONAL ELECTRIC ELECTRICITY POWER ENERGY HYDRO GAS WATER WASTE TRASH GARBAGE SEWER UTILITY UTILITIES \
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
    /// The person's own entry, with nothing found for it yet.
    let isTyped: Bool
    /// Tally can't tell whether it's a subscription, and the person hasn't said so.
    let isUnsure: Bool
    /// Between two that fit equally well, the higher one goes first.
    let standing: Int

    init(_ plan: Plan, on today: Day) {
        (identities, amount, currency) = (plan.identities, plan.amount, plan.currency)
        (isOver, isTyped) = (plan.status(on: today) == .ended, plan.isManual)
        isUnsure = plan.detection?.verdict == .unsure && plan.decision != .kept
        standing = plan.isCurrent(on: today) ? 2 : plan.isQuestion(on: today) ? 1 : 0
    }

    init(_ detection: Detection) {
        (identities, currency) = ([Identity(detection)], detection.currency)
        amount = detection.isPriceKnown ? detection.amount : nil
        (isOver, isTyped) = (detection.status == .ended, false)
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
            // Two bills from one company go by their names, "SoCalGas home" and "SoCalGas cabin", and then by their prices.
            let fits = open.flatMap { mine in left.compactMap { other in
                named[mine].fit(others[other]).map { (mine: mine, other: other, fit: $0, name: named[mine].hasSameName(as: others[other]) ? 1 : 0, gap: named[mine].gap(to: others[other])) }
            } }
            for pair in fits.sorted(by: { ($0.fit, $0.name, $1.gap, $1.mine, $1.other) > ($1.fit, $1.name, $0.gap, $0.mine, $0.other) }) where result[pair.mine] == nil && left.contains(pair.other) {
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

    private func gap(to other: Contender) -> Decimal { amount.flatMap { mine in other.amount.map { abs(mine - $0) } } ?? 0 }

    private func hasSameName(as other: Contender) -> Bool { identities.contains { mine in other.identities.contains(where: mine.hasSameName) } }

    func likeness(to other: Contender) -> Identity.Likeness? {
        // Someone who types "SoCalGas home" and "SoCalGas cabin" means two.
        if isTyped, other.isTyped, hasSameName(as: other) == false { return nil }
        return identities.flatMap { mine in other.identities.compactMap { mine.likeness(to: $0) } }.max { $0.rawValue < $1.rawValue }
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
