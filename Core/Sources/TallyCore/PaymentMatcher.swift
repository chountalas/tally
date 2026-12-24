import Foundation

/// Who a bank line or an email is about.
struct Identity {
    let key: String
    let name: String
    let service: Service?
    /// `APPLE.COM/BILL` with nothing to say which app.
    var isOpaque = false
}

/// Decides, in one place, which receipt belongs to which bank line.
///
/// A bank line and its receipt are the same money seen twice. Each receipt goes
/// to at most one line and each line keeps at most one receipt, so nothing is
/// counted twice and no plan borrows another's evidence. The surest pairs go
/// first: a line that names the business claims its receipt before a vague
/// `APPLE.COM/BILL` can.
struct PaymentMatcher {
    struct Line {
        let charge: Charge
        let descriptor: Descriptor
        let identity: Identity

        /// The line says who was paid, if only by a name nobody has heard of.
        fileprivate var isNamed: Bool { identity.isOpaque == false && (descriptor.processor != .paypal || identity.service != nil) }
    }

    private struct Receipt {
        let email: BillingEvent
        let identity: Identity
        let amount: Decimal
        /// The email without its `#1`, `#2`: one Apple receipt lists many apps.
        let message: Substring
        /// The subject without receipt numbers and dates.
        let wording: String
    }

    /// Who each line is about, once receipts have had their say.
    private(set) var identities: [String: Identity] = [:]
    /// Email id to the bank line that paid it.
    private(set) var paid: [String: String] = [:]
    /// Receipts for money no bank line shows, one per payment.
    private(set) var unbilled: Set<String> = []
    /// Lines whose receipt lists several items. The items stand in for them.
    private(set) var itemised: Set<String> = []
    /// `service|USD` to the currency the bank bills that service in.
    private(set) var billedCurrency: [String: String] = [:]

    private let lines: [Line]
    private var free: [Line]
    private var open: [Receipt]

    init(lines: [Line], emails: [BillingEvent], identify: (BillingEvent) -> Identity) {
        func receipts(_ isIncluded: (BillingEvent) -> Bool) -> [Receipt] {
            emails.filter(isIncluded).compactMap { email in
                guard let amount = email.amount, amount > 0 else { return nil }
                return Receipt(email: email, identity: identify(email), amount: amount, message: email.id.prefix { $0 != "#" }, wording: email.subject.lowercased().filter(\.isLetter))
            }.sorted { ($0.email.day, $0.email.id) < ($1.email.day, $1.email.id) }
        }
        self.lines = lines
        free = lines.sorted { ($0.charge.day, $0.charge.id) < ($1.charge.day, $1.charge.id) }
        let trusted = receipts { $0.isSenderVerified && ($0.kind == .charge || $0.kind == .started) }
        open = trusted
        for line in lines { identities[line.charge.id] = line.identity }
        var names: [String: [Identity]] = [:]

        pair(naming: &names) { line, receipt in
            guard line.isNamed, Self.isSameMoney(line, receipt) else { return nil }
            return Self.isSameBusiness(line, receipt) ? 0 : Self.sharesWord(line, receipt) || Self.isSameCompany(line, receipt) ? 1 : nil
        }
        // Tax added at the till, or a card billed in another currency.
        pair(naming: &names) { line, receipt in
            guard line.isNamed, Self.isSameBusiness(line, receipt) || Self.isSameCompany(line, receipt) else { return nil }
            guard line.charge.currency == receipt.email.currency ?? line.charge.currency else { return 1 }
            return Self.isWithTax(line.charge.amount, of: receipt.amount) || Self.isWithTax(receipt.amount, of: line.charge.amount) ? 0 : nil
        }
        nameVagueLines()
        let notices = receipts { $0.isSenderVerified && $0.kind == .renewalNotice }
        nameVagueLines(fromNotices: notices)
        nameSiblings()
        apply(names)

        // Money that left the account on cue vouches for a receipt whose sender
        // can't be checked. It says nothing for any other kind of email, since
        // prices are public.
        let settled = open
        open = receipts { $0.isSenderVerified == false && $0.kind == .charge }
        pair(naming: &names) { line, receipt in line.isNamed && Self.isSameMoney(line, receipt) && Self.isSameBusiness(line, receipt) ? 0 : nil }
        apply(names)

        // An invoice and a receipt for one payment are one payment.
        var counted = trusted.filter { paid[$0.email.id] != nil }
        for receipt in settled where receipt.email.kind == .charge && counted.contains(where: { Self.isCopy($0, receipt) }) == false {
            counted.append(receipt)
            unbilled.insert(receipt.email.id)
        }
    }

    // MARK: Pairing

    /// Pairs lines and receipts that `rank` accepts: lowest rank, then nearest.
    private mutating func pair(naming names: inout [String: [Identity]], rank: (Line, Receipt) -> Int?) {
        var candidates: [(rank: Int, distance: Int, line: Int, receipt: Int)] = []
        for (index, receipt) in open.enumerated() {
            var line = free.partitioningIndex { $0.charge.day >= receipt.email.day.adding(days: -3) }
            while line < free.count, free[line].charge.day <= receipt.email.day.adding(days: 6) {
                if let rank = rank(free[line], receipt) { candidates.append((rank, abs(free[line].charge.day - receipt.email.day), line, index)) }
                line += 1
            }
        }
        var (usedLines, usedReceipts): (Set<Int>, Set<Int>) = ([], [])
        for pair in candidates.sorted(by: { ($0.rank, $0.distance, $0.receipt, $0.line) < ($1.rank, $1.distance, $1.receipt, $1.line) })
        where usedLines.contains(pair.line) == false && usedReceipts.contains(pair.receipt) == false {
            let (line, receipt) = (free[pair.line], open[pair.receipt])
            usedLines.insert(pair.line)
            usedReceipts.insert(pair.receipt)
            paid[receipt.email.id] = line.charge.id
            if line.identity.service == nil {
                names[line.identity.key, default: []].append(receipt.identity)
            } else if line.identity.service?.kind == .mixed {
                identities[line.charge.id] = receipt.identity
            }
            if let currency = receipt.email.currency, currency != line.charge.currency { billedCurrency["\(receipt.identity.key)|\(currency)"] = line.charge.currency }
        }
        let claimed = usedReceipts.map { open[$0] }
        // A second email about a payment that is already paired adds nothing.
        for (index, receipt) in open.enumerated() where usedReceipts.contains(index) == false {
            if let original = claimed.first(where: { Self.isCopy($0, receipt) }) {
                paid[receipt.email.id] = paid[original.email.id]
                usedReceipts.insert(index)
            }
        }
        free = free.indices.filter { usedLines.contains($0) == false }.map { free[$0] }
        open = open.indices.filter { usedReceipts.contains($0) == false }.map { open[$0] }
    }

    /// `LANTERNLABS.COM` is Lantern Labs on every line, not only on the ones
    /// with a receipt.
    private mutating func apply(_ names: [String: [Identity]]) {
        let agreed = names.compactMapValues { found in Set(found.map(\.key)).count == 1 ? found.first : nil }
        for (id, identity) in identities where identity.service == nil && identity.isOpaque == false {
            if let name = agreed[identity.key] { identities[id] = name }
        }
    }

    // MARK: Vague lines

    /// Each vague line takes the first receipt that explains it. Two apps at one
    /// price pair off in date order: at worst their dates are swapped, while a
    /// receipt left over would count as a second payment.
    private mutating func nameVagueLines() {
        typealias Message = (items: [Receipt], total: Decimal)
        let messages: [Message] = Dictionary(grouping: open, by: \.message).values
            .map { items in (items, items.reduce(Decimal(0)) { $0 + $1.amount }) }
            .sorted { ($0.items[0].email.day, $0.total, $0.items[0].message) < ($1.items[0].email.day, $1.total, $1.items[0].message) }
        let vague = free.filter { $0.isNamed == false }.sorted { ($0.charge.day, $0.charge.amount, $0.charge.id) < ($1.charge.day, $1.charge.amount, $1.charge.id) }
        // Surest first: the name and the price, then the price, then the price with tax.
        let rules: [(Line, Message) -> Bool] = [
            { line, message in message.total == line.charge.amount && message.items.contains { Self.isSameBusiness(line, $0) || Self.sharesWord(line, $0) } },
            { line, message in message.total == line.charge.amount },
            { line, message in Self.isWithTax(line.charge.amount, of: message.total) }
        ]
        var (named, used): (Set<String>, Set<Substring>) = ([], [])
        for fits in rules {
            for line in vague where named.contains(line.charge.id) == false {
                guard let (items, _) = messages.first(where: { message in
                    used.contains(message.items[0].message) == false && Self.isNear(line.charge.day, message.items[0].email.day)
                        && Self.couldPay(line, message.items[0].email) && fits(line, message)
                }) else { continue }
                named.insert(line.charge.id)
                used.insert(items[0].message)
                if items.count == 1 {
                    identities[line.charge.id] = items[0].identity
                    paid[items[0].email.id] = line.charge.id
                } else {
                    itemised.insert(line.charge.id)
                }
            }
        }
        // The items of a shared receipt stay open: they are the payments now.
        open.removeAll { paid[$0.email.id] != nil }
    }

    private mutating func nameVagueLines(fromNotices notices: [Receipt]) {
        for line in free where line.isNamed == false && isUnnamed(line) {
            let fits = notices.filter { notice in
                notice.amount == line.charge.amount && Self.isNear(line.charge.day, notice.email.effectiveDay ?? notice.email.day) && Self.couldPay(line, notice.email)
            }
            if let first = fits.first, Set(fits.map(\.identity.key)).count == 1 { identities[line.charge.id] = first.identity }
        }
    }

    /// One receipt names the whole run: same price, same day of the month. Two
    /// apps that fit equally well leave the line unnamed. A line with a receipt
    /// of its own keeps the name on it, even one as plain as "Microsoft".
    private mutating func nameSiblings() {
        let receipted = Set(paid.values)
        let isOpen = { [self] (line: Line) in isUnnamed(line) && receipted.contains(line.charge.id) == false }
        let vague = lines.filter { ($0.isNamed == false || $0.identity.service?.kind == .mixed) && itemised.contains($0.charge.id) == false }
        let price = { (line: Line) in "\(line.identity.key) \(line.charge.amount) \(line.charge.currency)" }
        let named = Dictionary(grouping: vague.filter { isOpen($0) == false }, by: price)
        for line in vague where isOpen(line) {
            let fits = (named[price(line)] ?? []).map { (drift: Self.monthlyDrift($0.charge.day, line.charge.day), identity: identities[$0.charge.id]) }
            guard let nearest = fits.map(\.drift).min(), nearest <= 3 else { continue }
            let names = fits.filter { $0.drift == nearest }.compactMap(\.identity)
            if let first = names.first, Set(names.map(\.key)).count == 1 { identities[line.charge.id] = first }
        }
    }

    private func isUnnamed(_ line: Line) -> Bool {
        itemised.contains(line.charge.id) == false && identities[line.charge.id]?.key == line.identity.key
    }

    // MARK: Rules

    private static func isNear(_ charge: Day, _ email: Day) -> Bool { (-3...6).contains(charge - email) }

    private static func isSameMoney(_ line: Line, _ receipt: Receipt) -> Bool {
        line.charge.amount == receipt.amount && line.charge.currency == receipt.email.currency ?? line.charge.currency
    }

    /// Sales tax tops out around 15%.
    private static func isWithTax(_ amount: Decimal, of price: Decimal) -> Bool {
        amount >= price && amount <= price * Decimal(string: "1.16")!
    }

    /// Only Apple can send the receipt for an Apple charge.
    private static func couldPay(_ line: Line, _ email: BillingEvent) -> Bool {
        guard line.charge.currency == email.currency ?? line.charge.currency else { return false }
        return switch line.descriptor.processor {
        case .apple: email.store == .apple
        case .google: email.store == .google
        default: email.store != .apple
        }
    }

    private static func isSameBusiness(_ line: Line, _ receipt: Receipt) -> Bool {
        if line.identity.key == receipt.identity.key { return true }
        guard line.identity.service == nil else { return false }
        let (bank, email) = (letters(line.identity.key), letters(receipt.identity.key))
        return bank.count >= 4 && bank == email
    }

    /// `MSFT * E0600ABCDE` pays for Microsoft 365, whatever the two call it.
    private static func isSameCompany(_ line: Line, _ receipt: Receipt) -> Bool {
        guard line.identity.service?.kind == .mixed, let account = line.identity.service?.manageURL?.host() else { return false }
        return receipt.identity.service?.manageURL?.host() == account
    }

    private static func letters(_ key: String) -> String {
        (key.split(separator: ":").last ?? "").split(separator: " ").filter { ["com", "inc", "llc", "ltd", "co", "app", "io", "www"].contains($0) == false }.joined()
    }

    private static func sharesWord(_ line: Line, _ receipt: Receipt) -> Bool {
        guard line.identity.service == nil || line.identity.service?.kind == .mixed else { return false }
        let words = Set(line.descriptor.key.split(separator: " "))
        return receipt.identity.name.lowercased().split(separator: " ").contains { $0.count > 2 && fillers.contains($0) == false && words.contains($0) }
    }

    private static let fillers: Set<Substring> = ["the", "and", "for", "com", "inc", "llc", "ltd", "app", "apps", "www", "pro", "plus", "shop", "store", "club", "online"]

    /// An invoice and a receipt say it in different words. The same words twice
    /// are two payments, such as two accounts at one price.
    private static func isCopy(_ first: Receipt, _ second: Receipt) -> Bool {
        first.amount == second.amount && abs(first.email.day - second.email.day) <= 3 && first.email.currency == second.email.currency
            && first.identity.key == second.identity.key && first.message != second.message && first.wording != second.wording
    }

    /// How many days two charges are from being whole months apart.
    private static func monthlyDrift(_ first: Day, _ second: Day) -> Int {
        let months = Int((Double(second - first) / 30.44).rounded())
        return abs(first.adding(months: months) - second)
    }
}

private extension Array {
    /// The first index where `isPast` turns true, in an array sorted by it.
    func partitioningIndex(where isPast: (Element) -> Bool) -> Int {
        var (low, high) = (0, count)
        while low < high {
            let middle = (low + high) / 2
            if isPast(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
