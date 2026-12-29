import Foundation

/// An amount the way a statement prints it.
struct Figure {
    enum Mark { case none, minus, plus, credit, debit }

    let cents: Int
    let mark: Mark
    /// "€", when the statement prints one.
    let sign: String
    /// "CAD", when the statement prints it by the amount.
    let currency: String
    /// "- 2,000.00" can be a minus, or a dash in the empty column before it.
    let isLoose: Bool

    /// As a balance. One with a mark is the other way round: overdrawn, or money back on a card.
    var balance: Int { mark == .none || mark == .plus ? cents : -cents }
    /// As an amount, below zero with a minus or for a credit on a list of charges.
    var signed: Int { mark == .minus || mark == .credit ? -cents : cents }

    /// Whether it adds to a balance, when it has a sign that says so.
    var says: Bool? { mark == .plus ? true : mark == .minus && isLoose == false ? false : nil }

    /// One on a line, with the words between it and the one before.
    struct Placed {
        let figure: Figure
        let label: Substring
        /// Everything on the line before it.
        let before: Substring
        let end: String.Index
    }

    private static let codes = ["USD", "CAD", "EUR", "GBP", "AUD", "NZD", "CHF"]

    // Made once, since making one takes far longer than using it.
    nonisolated(unsafe) private static let pattern = /(?:[-−–—+(]\s?)?(?:(?:[$€£]|USD|CAD|EUR|GBP|AUD|NZD|CHF)\s?)?[-−–—]?(?:\d{1,3}(?:[.,]?\d{3}){0,3})?[.,]\d{2}\)?[-−]?(?:\s?(?:€|USD|CAD|EUR|GBP|AUD|NZD|CHF))?(?:\s?(?:CR|DR|OD|D)\b)?(?=\s|$)/

    static func all(in text: Substring) -> [Placed] {
        guard text.contains(where: \.isNumber) else { return [] }
        var end = text.startIndex
        var next = ""
        return text.matches(of: pattern).compactMap { match in
            let written = match.output, digits = written.filter(\.isNumber)
            // Not the end of a longer number, or of a date.
            guard match.range.lowerBound == text.startIndex || text[text.index(before: match.range.lowerBound)].isWhitespace, digits.count <= 11, let cents = Int(digits) else { return nil }
            let mark: Mark = written.hasSuffix("CR") ? .credit : written.hasSuffix("OD") ? .minus : written.hasSuffix(" D") || written.hasSuffix("DR") ? .debit : written.contains("+") ? .plus : written.contains { "-−–—(".contains($0) } ? .minus : .none
            // "USD 11.04 CAD 15.49" is one before each. In "11.04 USD 15.49 CAD" they come after.
            let printed = codes.compactMap { code in written.firstRange(of: code).map { ($0.lowerBound, code) } }.sorted { $0.0 < $1.0 }.map(\.1)
            // "€11.99 USD 13.05" is one of each too.
            let own = written.contains("€") ? "EUR" : written.contains("£") ? "GBP" : nil
            let isNext = own != nil && printed.count == 1 && printed[0] != own
            let currency = isNext ? "" : printed.first ?? next
            next = isNext ? printed[0] : printed.count > 1 ? printed[1] : ""
            defer { end = match.range.upperBound }
            return Placed(
                figure: Figure(
                    cents: cents, mark: mark, sign: written.first { "€£".contains($0) }.map(String.init) ?? "",
                    currency: currency, isLoose: written.contains(/^\S\s/)
                ),
                label: text[end..<match.range.lowerBound], before: text[..<match.range.lowerBound], end: match.range.upperBound
            )
        }
    }

    /// "13.05 871.46" has no date in it, although 13.05 can be one.
    static func isAll(of text: Substring) -> Bool {
        guard let first = trailing(all(in: text), in: text).first else { return false }
        return first.before.allSatisfy(\.isWhitespace)
    }

    /// The amounts a line ends with.
    static func trailing(_ all: [Placed], in text: Substring) -> [Placed] {
        var end = text.endIndex
        return all.reversed().prefix { one in
            defer { end = one.before.endIndex }
            return text[one.end..<end].allSatisfy(\.isWhitespace)
        }.reversed()
    }
}
