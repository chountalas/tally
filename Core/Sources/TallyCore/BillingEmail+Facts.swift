import Foundation

/// Amounts, dates and billing periods as emails write them.
extension BillingEmailParser {
    struct Money: Equatable {
        let value: Decimal
        let currency: String
    }

    static func money(in raw: String) -> [Money] {
        // Microsoft writes `USD 99.99`; read it as `$99.99 USD`.
        let text = raw.replacing(/\b(USD|CAD|EUR|GBP|AUD)\s?(\d[\d,]*(?:\.\d{2})?)\b/) { "$\($0.2) \($0.1)" }
        return text.matches(of: moneyPattern).compactMap { match -> Money? in
            let digits = String(match.output.4)
            let normalized: String
            // `12,99` is a price; `1,299` and `1,299.00` are thousands.
            if let comma = digits.lastIndex(of: ","), digits.contains(".") == false, digits.distance(from: comma, to: digits.endIndex) == 3 {
                normalized = digits.replacing(",", with: ".")
            } else {
                normalized = digits.replacing(",", with: "")
            }
            guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
            let prefix = String(match.output.1 ?? "").uppercased()
            let symbol = String(match.output.2)
            let suffix = String(match.output.5 ?? "").uppercased()
            let named = suffix.isEmpty ? String(match.output.3 ?? "").uppercased() : suffix
            let currency = if named.isEmpty == false { named }
                else if symbol == "€" { "EUR" }
                else if symbol == "£" { "GBP" }
                else if prefix.hasPrefix("CA") || prefix == "C" { "CAD" }
                else if prefix.hasPrefix("AU") || prefix == "A" { "AUD" }
                else { "USD" }
            return Money(value: value, currency: currency)
        }
    }

    // prefix, symbol, leading code, digits, trailing code
    nonisolated(unsafe) private static let moneyPattern =
        /\b(US|CA|CDN|C|AU|A|NZ)?([$€£])\s?(USD|CAD|EUR|GBP|AUD)?\s?(\d{1,3}(?:[,]\d{3})+(?:\.\d{2})?|\d+(?:[.,]\d{2})?)(?:\s?(USD|CAD|EUR|GBP|AUD)\b)?/

    static func amount(in lines: [String], kind: BillingEvent.Kind) -> (new: Decimal, old: Decimal?, currency: String)? {
        if kind == .priceChange {
            let text = lines.joined(separator: "\n")
            if let match = text.firstMatch(of: /(?i)from ([^.\n]{0,8}\d[\d.,]*[^\n]{0,14}?) to ([^\n]{0,8}\d[\d.,]*)/) {
                let (old, new) = (money(in: String(match.1)), money(in: String(match.2)))
                if let old = old.first, let new = new.first { return (new.value, old.value, new.currency) }
            }
            let all = money(in: text)
            guard all.count >= 2 else { return all.first.map { ($0.value, nil, $0.currency) } }
            let pair = [all[0], all[1]].sorted { $0.value < $1.value }
            return (pair[1].value, pair[0].value, pair[1].currency)
        }
        for label in amountLabels {
            for (index, line) in lines.enumerated() where line.lowercased().replacing(/sub-?\s?total/, with: "").contains(label) {
                // The figure sits on the label's own line or in the next cell.
                for candidate in lines[index..<min(lines.count, index + 3)] {
                    if let found = money(in: candidate).last, found.value > 0 { return (found.value, nil, found.currency) }
                }
            }
        }
        return money(in: lines.prefix(60).joined(separator: "\n")).first { $0.value > 0 }.map { ($0.value, nil, $0.currency) }
    }

    private static let amountLabels = [
        "amount paid", "you paid", "total paid", "amount charged", "total charged", "grand total", "order total", "amount due", "payment amount", "renewal price", "you'll be charged", "will be charged", "payment of", "total", "price", "amount"
    ]

    // MARK: Dates

    static func effectiveDay(in lines: [String], kind: BillingEvent.Kind, sent: Day) -> Day? {
        // A receipt's own date is not the next renewal.
        let earliest = sent.adding(days: kind == .charge ? 4 : -2)
        // `Renewal date: …` beats a sentence that happens to say "renew".
        return labelledDay(in: lines, labels: kind == .priceChange ? ["starting", "effective", "beginning", "will increase", "will change"] : [], sent: sent, earliest: earliest)
            ?? labelledDay(in: lines, labels: strongDateLabels, sent: sent, earliest: earliest)
            ?? labelledDay(in: lines, labels: dateLabels, sent: sent, earliest: earliest)
    }

    private static func labelledDay(in lines: [String], labels: [String], sent: Day, earliest: Day) -> Day? {
        for (index, line) in lines.prefix(120).enumerated() {
            let lower = line.lowercased()
            guard let range = labels.lazy.compactMap({ lower.range(of: $0) }).first else { continue }
            let tail = String(lower[range.lowerBound...])
            if let day = day(in: tail), day >= earliest { return day }
            if let match = tail.firstMatch(of: /in (\d{1,2}) (day|week)/), let count = Int(match.1) {
                return sent.adding(days: match.2 == "week" ? count * 7 : count)
            }
            if index + 1 < lines.count, let day = day(in: lines[index + 1]), day >= earliest { return day }
        }
        return nil
    }

    private static let strongDateLabels = [
        "renewal date", "renews on", "renew on", "next billing", "next payment", "next charge", "next invoice", "next order", "trial ends", "trial will end", "access until", "available until"
    ]

    private static let dateLabels = [
        "renews", "renew on", "renewal date", "automatically renew", "will renew", "next billing", "next payment", "next charge", "next invoice", "next order", "be charged on", "charged on", "trial ends", "trial will end",
        "ends on", "end of your billing period", "expires on", "expires", "access until", "available until", "valid until", "until", "renewal", "renew"
    ]

    static func day(in text: String) -> Day? {
        let lower = text.lowercased()
        if let match = lower.firstMatch(of: /\b([a-zé]{3,9})\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(20\d{2})\b/), let month = month(match.1), let day = Int(match.2), let year = Int(match.3), day <= 31 {
            return Day(year, month, day)
        }
        if let match = lower.firstMatch(of: /\b(\d{1,2})(?:st|nd|rd|th)?\s+([a-zé]{3,9})\.?,?\s+(20\d{2})\b/), let month = month(match.2), let day = Int(match.1), let year = Int(match.3), day <= 31 {
            return Day(year, month, day)
        }
        if let match = lower.firstMatch(of: /\b(20\d{2})-(\d{2})-(\d{2})\b/), let year = Int(match.1), let month = Int(match.2), let day = Int(match.3), (1...12).contains(month) {
            return Day(year, month, day)
        }
        if let match = lower.firstMatch(of: /\b(\d{1,2})\/(\d{1,2})\/(20\d{2})\b/), let first = Int(match.1), let second = Int(match.2), let year = Int(match.3) {
            return first > 12 ? Day(year, min(second, 12), first) : Day(year, max(first, 1), second)
        }
        return nil
    }

    private static func month(_ name: Substring) -> Int? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let key = name.prefix(3)
        return months.firstIndex(of: String(key)).map { $0 + 1 }
    }

    // MARK: Cadence

    /// `Dec 4 – Jan 4, 2027`, the billing period on a Stripe invoice line.
    static func billingPeriod(in lines: [String]) -> Cadence? {
        for line in lines.prefix(80) {
            guard let match = line.firstMatch(of: /([A-Z][a-z]{2,8}\.? \d{1,2})(?:, (20\d{2}))?\s*[–—-]\s*([A-Z][a-z]{2,8}\.? \d{1,2}), (20\d{2})/),
                  let end = day(in: "\(match.3), \(match.4)"),
                  var start = day(in: "\(match.1), \(match.2 ?? match.4)") else { continue }
            if start > end { start = start.adding(months: -12) }
            if let cadence = Cadence.nearest(toDays: end - start) { return cadence }
        }
        return nil
    }

    package static func cadence(in text: String, subject: String) -> Cadence? {
        for source in [subject, String(text.prefix(4000))] {
            // The earliest mention wins: footers often list every plan.
            let found = cadenceWords.compactMap { word, cadence in source.range(of: word).map { ($0.lowerBound, cadence) } }
            if let first = found.min(by: { $0.0 < $1.0 }) { return first.1 }
        }
        return nil
    }

    private static let cadenceWords: [(String, Cadence)] = [
        ("every 3 months", .quarterly), ("quarterly", .quarterly), ("3 months)", .quarterly), ("every 2 months", .bimonthly), ("every 6 months", .semiannual), ("6 months)", .semiannual),
        ("per year", .annual), ("/year", .annual), ("/yr", .annual), ("yearly", .annual), ("annual", .annual), ("(1 year)", .annual), ("1 year)", .annual), ("/1 year", .annual), ("(1 an)", .annual), ("every year", .annual), ("12 months", .annual), ("a year", .annual),
        ("per month", .monthly), ("/month", .monthly), ("/mo", .monthly), ("monthly", .monthly), ("(1 month)", .monthly), ("/1 month", .monthly), ("every month", .monthly), ("a month", .monthly), ("every 30 days", .monthly), ("each month", .monthly),
        ("per week", .weekly), ("/week", .weekly), ("weekly", .weekly), ("(1 week)", .weekly), ("every week", .weekly), ("every 2 weeks", .biweekly), ("every 4 weeks", .fourWeeks), ("every 28 days", .fourWeeks)
    ]
}
