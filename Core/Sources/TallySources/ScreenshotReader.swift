import CoreGraphics
import Foundation
import ImageIO
import TallyCore
import Vision

/// A subscription in a picture, such as the iPhone's own list of them. The person
/// looks it over before it counts.
public struct SeenSubscription: Hashable, Sendable {
    public let name: String
    public let serviceID: String?
    public private(set) var amount: Decimal?
    /// Only when the picture says it. Without it the price is in the device's own.
    public private(set) var currency: String?
    /// Only when the picture says it, since a guess would count as the person's own word.
    public private(set) var cadence: Cadence?
    public private(set) var nextDay: Day?

    fileprivate func canBe(_ other: SeenSubscription) -> Bool {
        name.lowercased() == other.name.lowercased() && (nextDay == nil || other.nextDay == nil || nextDay == other.nextDay)
            && (amount == nil || other.amount == nil || (amount, currency) == (other.amount, other.currency))
    }

    fileprivate mutating func fill(from other: SeenSubscription) {
        if amount == nil { (amount, currency) = (other.amount, other.currency) }
        cadence = cadence ?? other.cadence
        nextDay = nextDay ?? other.nextDay
    }
}

/// What a picture has in it.
public struct SeenPicture: Hashable, Sendable {
    public internal(set) var subscriptions: [SeenSubscription] = []
    /// Names of those that don't clearly go on, for the person to hear about.
    public internal(set) var leftOut: [String] = []
    /// The first line of what stands at the top, when that may be the plan of one whose name has scrolled away. With its day.
    var cutOff: [String: Day?] = [:]

    public var leftOutNote: String? {
        let unclear = leftOut.isEmpty ? [] : ["Tally left out \(leftOut.formatted(.list(type: .and))), because it couldn’t tell if \(leftOut.count == 1 ? "it renews" : "they renew")."]
        let notes = unclear + cutOff.keys.sorted().map { "“\($0)” at the top of a picture looks cut off, so it isn’t here." }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }

    public func filter(_ isWanted: (SeenSubscription) -> Bool, leavingOut isWorthSaying: (String) -> Bool) -> SeenPicture {
        SeenPicture(subscriptions: subscriptions.filter(isWanted), leftOut: leftOut.filter(isWorthSaying), cutOff: cutOff)
    }

    /// A long list takes a few screenshots, and those overlap. Two in one picture are always two.
    public static func joined(_ pictures: [SeenPicture]) -> SeenPicture {
        var all = SeenPicture()
        for picture in pictures {
            var free = Array(all.subscriptions.indices)
            for new in picture.subscriptions {
                let same = free.filter { all.subscriptions[$0].canBe(new) }
                if let index = same.first(where: { all.subscriptions[$0].nextDay == new.nextDay && all.subscriptions[$0].amount == new.amount }) ?? same.first {
                    free.removeAll { $0 == index }
                    all.subscriptions[index].fill(from: new)
                } else {
                    all.subscriptions.append(new)
                }
            }
        }
        // Unclear or cut off in one picture, and whole in the next.
        var said = Set(all.subscriptions.map(\.name))
        all.leftOut = pictures.flatMap(\.leftOut).filter { said.insert($0).inserted }
        let days = Set(all.subscriptions.compactMap(\.nextDay))
        for picture in pictures { all.cutOff.merge(picture.cutOff.filter { $0.value.map(days.contains) != true }) { $1 } }
        return all
    }
}

public enum ScreenshotReader {
    public enum Failure: LocalizedError {
        case unreadable, nothingFound

        public var errorDescription: String? {
            switch self {
            case .unreadable: "Tally can’t open that picture."
            case .nothingFound: "Tally couldn’t find a subscription that renews in that picture. It reads the Subscriptions page in your iPhone’s Settings, in English."
            }
        }
    }

    /// Longer than any phone screen, so a tall screenshot stays sharp.
    private static let mostPixels = 6000
    /// A small file can hold a picture that fills the memory once it's opened. The largest photos a phone takes are 48 million.
    private static let mostArea = 60_000_000

    public static func read(_ data: Data, today: Day = .today()) async throws -> SeenPicture {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: mostPixels
        ] as CFDictionary
        guard data.count <= StatementReader.mostBytes, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              // One with more bits to a colour takes that much more.
              case let depth = facts[kCGImagePropertyDepth] as? Int ?? 32, width > 0, height > 0, height <= mostArea * 8 / max(8, depth) / width,
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw Failure.unreadable }
        let found = subscriptions(in: PageText.rows(try await pieces(in: picture)), today: today)
        guard found.subscriptions.isEmpty == false else { throw Failure.nothingFound }
        return found
    }

    /// Read on the device, with Apple's own text recognition.
    private static func pieces(in picture: CGImage) async throws -> [PageText.Piece] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // It would turn "HLU*HULU" into words.
        request.usesLanguageCorrection = false
        let size = CGSize(width: picture.width, height: picture.height)
        return try await request.perform(on: picture).compactMap { found in
            found.topCandidates(1).first.map { PageText.Piece(text: $0.string, box: found.boundingBox.toImageCoordinates(size, origin: .lowerLeft)) }
        }
    }

    /// Only what says that it renews counts. Anything else is left out, and named unless it says that it ended.
    static func subscriptions(in rows: [[PageText.Piece]], today: Day) -> SeenPicture {
        // Names, plans and "Renews January 12" start at one edge. Headings and the words in icons are to the left of it.
        let edge = rows.lazy.flatMap { row in row.indices.lazy.map { Array(row[$0...]) } }.first { goesOn(text(of: $0)) != nil }?.first?.box
        guard let edge else { return SeenPicture() }
        let lines = rows.map { row in row.filter { $0.box.minX > edge.minX - edge.height } }.filter { $0.isEmpty == false }
        var seen = SeenPicture()
        for (index, block) in blocks(of: lines).enumerated() { read(block, isFirst: index == 0, today: today, into: &seen) }
        return seen
    }

    /// The lines that stand close together, down to the one that says how it goes on.
    private static func blocks(of lines: [[PageText.Piece]]) -> [[[PageText.Piece]]] {
        var blocks: [[[PageText.Piece]]] = []
        for line in lines {
            let last = blocks.last?.last
            let isClose = last.map { $0[0].box.minY - line[0].box.maxY < line[0].box.height * 1.2 } ?? false
            let isOver = last.map { goesOn(text(of: $0)) != nil || text(of: $0).contains(ended) } ?? false
            // "Canceled" under "Renews January 12" is about the same one.
            if isClose, isOver == false || text(of: line).contains(ended) { blocks[blocks.count - 1].append(line) } else { blocks.append([line]) }
        }
        return blocks
    }

    private static func read(_ block: [[PageText.Piece]], isFirst: Bool, today: Day, into seen: inout SeenPicture) {
        let isStatus = { (line: [PageText.Piece]) in goesOn(text(of: line)) != nil }
        let status = block.lazy.compactMap { goesOn(text(of: $0)) }.first
        var words = block.filter { isStatus($0) == false }.joined().map(\.text)
        // The name can share its piece with the price: "Netflix $15.49".
        guard let index = words.firstIndex(where: { name(in: $0).contains(where: \.isLetter) }) else { return }
        let name = name(in: words[index]).trimmingCharacters(in: .whitespaces), service = ServiceCatalog.standard.service(typed: name)
        words[index] = String(words[index].dropFirst(Self.name(in: words[index]).count))

        let prices = (words + block.filter(isStatus).map(text)).flatMap(prices)
        let hasEnded = block.contains { text(of: $0).contains(ended) }
        // At the top of a picture the name can be cut off, which leaves the plan. A price stands beside the name.
        let isCutOff = isFirst && block.count == 2 && service == nil && Self.prices(in: text(of: block[0])).isEmpty
        if isCutOff, let status, hasEnded == false {
            seen.cutOff.updateValue(nextDay(in: status.date, cadence: periods(in: name).first?.cadence, today: today), forKey: name)
            return
        }
        // A card's "Next payment" is about what is owed.
        guard let status, hasEnded == false, isCutOff == false, (2...5).contains(block.count), status.isRenewal || service != nil else {
            let isOne = status != nil || service != nil || prices.isEmpty == false || (block.count > 1 && words.contains { periods(in: $0).isEmpty == false })
            if isOne, status != nil || hasEnded == false { seen.leftOut.append(service?.name ?? name) }
            return
        }
        let billed = words.lazy.compactMap { $0.lowercased().firstMatch(of: /\b(?:billed|paid|charged) (.+)/) }.first.map { Set(periods(in: String($0.1))) } ?? []
        let said = billed.isEmpty ? Set(words.flatMap(periods) + prices.compactMap(\.period)) : billed
        // With two different ones it can't tell which is right.
        let period = said.count == 1 ? said.first : nil
        // "$8 a month, billed yearly" isn't what gets charged.
        let price = Set(prices.map { Price(amount: $0.amount, currency: $0.currency) }).count == 1 && prices.allSatisfy { $0.period == nil || $0.period == period } ? prices.first : nil
        seen.subscriptions.append(SeenSubscription(
            name: service?.name ?? name, serviceID: service?.id, amount: price?.amount, currency: price?.currency, cadence: period?.cadence,
            nextDay: nextDay(in: status.date, cadence: period?.cadence, today: today)
        ))
    }

    private static func text(of line: [PageText.Piece]) -> String { line.map(\.text).joined(separator: " ") }

    private static func name(in text: String) -> String {
        String(text[..<(text.matches(of: pricePattern).first { price($0, before: text[$0.range.upperBound...]) != nil }?.range.lowerBound ?? text.endIndex)])
    }

    // MARK: Going on

    /// Says that it goes on, followed by when. "Renews: off" has no day, and "Will not renew" doesn't begin like this.
    private static func goesOn(_ text: String) -> (date: Substring, isRenewal: Bool)? {
        if let match = text.prefixMatch(of: renews) {
            let rest = text[match.range.upperBound...]
            return rest.contains(where: \.isNumber) ? (rest, true) : nil
        }
        guard let match = text.prefixMatch(of: nextPayment) else { return nil }
        let rest = text[match.range.upperBound...]
        // "Next payment: $15.49 on Jan 12"
        let date = rest.prefixMatch(of: pricePattern).flatMap { price($0, before: rest[$0.range.upperBound...]) == nil ? nil : rest[$0.range.upperBound...].trimmingPrefix(/\s?(?:on )?/) } ?? rest
        return PrintedDate(leading: date, isDayFirst: false) == nil ? nil : (date, false)
    }

    nonisolated(unsafe) private static let renews = /(?i)(?:your )?(?:(?:subscription|membership|plan) )?(?:(?:auto-?|automatically )?renews|will (?:auto-?|automatically )?renew)\b(?: on)?:? ?/
    nonisolated(unsafe) private static let nextPayment = /(?i)next (?:payment|billing|charge)\b(?: date)?:?(?: on)? ?/
    /// Only decides whether one that is left out gets a mention.
    nonisolated(unsafe) private static let ended = /(?i)\b(?:expire[sd]?|expiring|end(?:s|ed)|cancel(?:s|l?ed)?)\b/

    // MARK: Prices

    /// A number with a currency next to it. Without an amount it's a price that can't be read, which is not the same as no price.
    private struct Price: Hashable {
        var amount: Decimal?
        var currency: String?
        var period: Period?
    }

    // currency, digits, currency
    nonisolated(unsafe) private static let pricePattern =
        /(\p{L}{0,3}\p{Sc}|\b[A-Z]{3})?\s?(\d{1,3}(?:[ \u{A0}\u{202F}]\d{3})+(?:[.,]\d+)?\b|\d(?:[\d.,'’]*\d)?)(?:(\s?)(\p{Sc}|[A-Z]{3}\b|\p{Ll}{2}\b)(?!\d))?/

    private static func prices(in text: String) -> [Price] {
        text.matches(of: pricePattern).compactMap { price($0, before: text[$0.range.upperBound...]) }
    }

    private static func price(_ match: Regex<(Substring, Substring?, Substring, Substring?, Substring?)>.Match, before rest: Substring) -> Price? {
        let marks = [match.4, match.1].compactMap(\.self)
        let isMark = { (mark: Substring) in codes[mark] != nil || mark.contains { $0.unicodeScalars.first?.properties.generalCategory == .currencySymbol } || String(mark) == Locale.current.currencySymbol }
        // "$15.49 CAD" is in Canadian dollars, and the "$" says no more than that.
        guard let mark = marks.first(where: isMark) else { return nil }
        // In "3 € 15,49" it could belong to either.
        let isEither = match.1 == nil && match.3?.isEmpty == false && rest.prefixMatch(of: /\s\d/) != nil
        let own = String(mark) == Locale.current.currencySymbol
        guard isEither == false, own || mark == "$" || codes[mark] != nil, let amount = amount(match.2) else { return Price() }
        // Many countries have their own dollars.
        let period = rest.prefixMatch(of: /\s?(?:\/|per |an? |every ).{2,12}/).flatMap { periods(in: String($0.0)).first }
        return Price(amount: amount, currency: own ? nil : codes[mark] ?? "USD", period: period)
    }

    /// 15.49, 1,299.00 or 1.299,00. Anything else is left for the person.
    private static func amount(_ digits: Substring) -> Decimal? {
        guard let match = digits.wholeMatch(of: /(\d{1,3}(?:,\d{3})+|\d{1,3}(?:\.\d{3})+|\d{1,3}(?:['’]\d{3})+|\d{1,6})(?:[.,](\d{2}))?/) else { return nil }
        guard let amount = Decimal(string: "\(match.1.filter(\.isNumber)).\(match.2 ?? "0")"), amount > 0 else { return nil }
        return amount
    }

    private static let codes: [Substring: String] = [
        "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR", "US$": "USD", "C$": "CAD", "CA$": "CAD", "A$": "AUD", "AU$": "AUD", "NZ$": "NZD", "HK$": "HKD", "S$": "SGD", "R$": "BRL", "MX$": "MXN"
    ].merging(["USD", "CAD", "EUR", "GBP", "AUD", "NZD", "CHF", "INR", "JPY", "SEK", "NOK", "DKK", "MXN", "BRL", "HKD", "SGD", "PLN"].map { (Substring($0), $0) }) { $1 }

    // MARK: How often

    private struct Period: Hashable {
        /// Zero for one it can't tell.
        let count: Int
        let isWeeks: Bool

        var cadence: Cadence? {
            switch (isWeeks, count) {
            case (true, 1): .weekly
            case (true, 2): .biweekly
            case (true, 4): .fourWeeks
            case (false, 1): .monthly
            case (false, 2): .bimonthly
            case (false, 3): .quarterly
            case (false, 6): .semiannual
            case (false, 12): .annual
            default: nil
            }
        }
    }

    /// A plan's label is short, so "Pro 1 Year" says enough. An email needs "per year".
    private static func periods(in text: String) -> [Period] {
        text.lowercased().matches(of: /\b(?:(semi|half|bi|other|twice an?|two|three|six)[ -]?)?(?:(\d{1,3})[ -]?)?(week|month|mo|quarter|year|yr|annual)(?:s|ly)?\b/).map { match in
            let count = match.1 == nil ? match.2.map { Int($0) ?? 0 } ?? 1 : 0
            return switch match.3 {
            case "week": Period(count: count, isWeeks: true)
            case "quarter": Period(count: count * 3, isWeeks: false)
            case "month", "mo": Period(count: count, isWeeks: false)
            default: Period(count: count * 12, isWeeks: false)
            }
        }
    }

    // MARK: Dates

    /// Without a year it means the next time that day comes round.
    private static func nextDay(in text: Substring, cadence: Cadence?, today: Day) -> Day? {
        // 1/2 the way the person's own country writes it.
        let isDayFirst = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current)?.first == "d"
        guard let date = PrintedDate(leading: text, isDayFirst: isDayFirst) else { return nil }
        let year = today.components.year
        if let printed = date.year { return date.day(in: printed).map { upcoming($0, cadence: cadence, anchor: date.number, today: today) } }
        guard let day = [year, year + 1].lazy.compactMap(date.day).first(where: { $0 >= today }) else { return nil }
        // Further away than it can be, so the screenshot is from before that day.
        guard day - today > cadence?.approximateDays ?? 330, let past = [year, year - 1].lazy.compactMap(date.day).first(where: { $0 < today }), today - past < day - today else { return day }
        return upcoming(past, cadence: cadence, anchor: date.number, today: today)
    }

    /// Stays in the past without a cadence. The next one is counted from there once a charge shows how often.
    private static func upcoming(_ day: Day, cadence: Cadence?, anchor: Int, today: Day) -> Day {
        guard day < today, let cadence else { return day }
        return cadence.upcoming(after: day, onOrAfter: today, anchor: anchor)
    }
}
