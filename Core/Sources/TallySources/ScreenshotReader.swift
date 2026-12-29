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

    /// A long list takes a few screenshots, and those overlap. One name with two dates is two subscriptions.
    public static func joined(_ seen: [SeenSubscription]) -> [SeenSubscription] {
        seen.reduce(into: []) { list, new in
            guard let index = list.firstIndex(where: {
                $0.name.lowercased() == new.name.lowercased() && ($0.nextDay == nil || new.nextDay == nil || $0.nextDay == new.nextDay)
            }) else { list.append(new); return }
            if list[index].amount == nil { (list[index].amount, list[index].currency) = (new.amount, new.currency) }
            list[index].cadence = list[index].cadence ?? new.cadence
            list[index].nextDay = list[index].nextDay ?? new.nextDay
        }
    }
}

public enum ScreenshotReader {
    public enum Failure: LocalizedError {
        case unreadable, nothingFound

        public var errorDescription: String? {
            switch self {
            case .unreadable: "Tally can’t open that picture."
            case .nothingFound: "Tally couldn’t find any subscriptions in that picture. A screenshot of the Subscriptions page in your iPhone’s Settings works best."
            }
        }
    }

    /// Longer than any phone screen, so a tall screenshot stays sharp.
    private static let mostPixels = 6000
    /// A small file can hold a picture that fills the memory once it's opened. The largest photos a phone takes are 48 million.
    private static let mostArea = 60_000_000

    public static func read(_ data: Data, today: Day = .today()) async throws -> [SeenSubscription] {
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
        guard found.isEmpty == false else { throw Failure.nothingFound }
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

    static func subscriptions(in rows: [[PageText.Piece]], today: Day) -> [SeenSubscription] {
        // In a list of subscriptions where none renews, all of them were cancelled.
        let isList = rows.joined().contains { $0.text.prefixMatch(of: status) != nil || $0.text.prefixMatch(of: foreignStatus) != nil }
        return SeenSubscription.joined(isList ? renewing(in: rows, today: today) : priced(in: rows))
    }

    /// The line under a subscription, with the part that says it goes on.
    nonisolated(unsafe) private static let status =
        /(?i)(?:your )?(?:(?:subscription|membership|plan|access) )?(?:((?:auto-?)?renews|will (?:auto-?)?renew|next (?:payment|billing|charge))\b(?: date)?:?(?: on)? ?|(?:will )?(?:expire[sd]?|expiring|end(?:s|ed|ing)|(?:be )?cancell?ed)\b)/
    /// The same in other languages, which it can't read. Better nothing than one that was cancelled.
    nonisolated(unsafe) private static let foreignStatus =
        /(?i)(?:verlängert|läuft|endet|renouvellement|expire|se renueva|caduca|vence|si rinnova|scade|renova|expira|wordt verlengd|verloopt)\b/

    /// The App Store and Google Play write a name, then the plan, then "Renews January 12".
    private static func renewing(in rows: [[PageText.Piece]], today: Day) -> [SeenSubscription] {
        var found: [SeenSubscription] = []
        var start = 0
        for (index, row) in rows.enumerated() {
            guard let last = row.first(where: { $0.text.prefixMatch(of: status) != nil }), let match = last.text.prefixMatch(of: status) else { continue }
            defer { start = index + 1 }
            // Those that expire were cancelled already.
            guard match.1 != nil else { continue }

            // Headings stand to the left of the names, or further away. The words in an icon are to the left too.
            let aligned = { (row: [PageText.Piece]) in row.filter { $0.box.minX > last.box.minX - last.box.height } }
            var lines = [aligned(row)]
            for line in rows[start..<index].map(aligned).filter({ $0.isEmpty == false }).suffix(4).reversed() {
                guard let above = line.first, let below = lines.first?.first, above.box.minY - below.box.maxY < below.box.height * 1.2 else { break }
                lines.insert(line, at: 0)
            }
            guard lines.count > 1, let name = lines.first?.first?.text.trimmingCharacters(in: .whitespaces), name.contains(where: \.isLetter) else { continue }
            let service = ServiceCatalog.standard.service(typed: name)
            // At the top of a picture the name can be cut off, which leaves the plan.
            if start == 0, lines.count == 2, service == nil, cadence(in: name) != nil { continue }

            let words = lines.joined().dropFirst().filter { $0.text != last.text }.map(\.text).joined(separator: " ")
            // Beside the date a price needs its sign, or 12.01 would be one.
            let price = price(in: words) ?? prices(in: last.text).first(where: \.isMarked)
            let cadence = cadence(in: words, price: price)
            found.append(SeenSubscription(
                name: service?.name ?? name, serviceID: service?.id, amount: price?.amount, currency: price?.currency, cadence: cadence,
                nextDay: nextDay(in: last.text[match.range.upperBound...], cadence: cadence, today: today)
            ))
        }
        return found
    }

    /// Anything else, such as a list of charges: the services Tally knows, with a price beside them.
    private static func priced(in rows: [[PageText.Piece]]) -> [SeenSubscription] {
        rows.compactMap { row in
            let words = row.map(\.text).joined(separator: " ")
            guard let price = price(in: words), price.isIncoming == false, let service = ServiceCatalog.standard.service(matching: Descriptor(words)),
                  service.kind == .subscription, service.isGeneric == false else { return nil }
            return SeenSubscription(
                name: service.name, serviceID: service.id, amount: price.amount, currency: price.currency, cadence: cadence(in: words, price: price), nextDay: nil
            )
        }
    }

    // MARK: Prices

    private struct Price {
        let amount: Decimal
        let currency: String?
        /// With a currency next to it, so it can't be a date.
        let isMarked: Bool
        /// Money that came back.
        let isIncoming: Bool
        let isAtStart: Bool
        let rest: Substring
    }

    private static func price(in text: String) -> Price? {
        let all = prices(in: text)
        // "28.12 NETFLIX 15,49" opens with its date.
        return all.first(where: \.isMarked) ?? all.first { $0.isAtStart == false } ?? all.first
    }

    // plus sign, currency, digits, currency
    nonisolated(unsafe) private static let pricePattern =
        /(\+)?(\b(?:US|CA?|AU?|NZ)\$|[$€£¥₹]|\b(?:USD|CAD|EUR|GBP|AUD|NZD|CHF|INR|JPY|SEK|NOK|DKK|MXN|BRL)\b)?\s?(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?|\d{1,5}(?:[.,]\d{2})?)(?![.,]?\d)(?:\s?([€£₹]|(?:USD|CAD|EUR|GBP|AUD|NZD|CHF|INR|JPY|SEK|NOK|DKK|MXN|BRL)\b)(?!\s?\d))?/

    private static func prices(in text: String) -> [Price] {
        text.matches(of: pricePattern).compactMap { match in
            // The end of a longer number, or of a date.
            if let before = text[..<match.range.lowerBound].last, match.2 == nil, before.isNumber || ".,".contains(before) { return nil }
            let digits = match.3, mark = match.4 ?? match.2
            let hasCents = digits.count > 3 && digits.dropLast(2).last?.isNumber == false
            guard mark != nil || hasCents else { return nil }
            let whole = digits.dropLast(hasCents ? 3 : 0).filter(\.isNumber)
            guard let amount = Decimal(string: hasCents ? "\(whole).\(digits.suffix(2))" : whole), amount > 0 else { return nil }
            return Price(
                amount: amount, currency: mark.flatMap(currency), isMarked: mark != nil, isIncoming: match.1 != nil,
                isAtStart: match.range.lowerBound == text.startIndex, rest: text[match.range.upperBound...]
            )
        }
    }

    private static func currency(_ mark: Substring) -> String? {
        switch mark {
        case "€": "EUR"
        case "£": "GBP"
        case "¥": "JPY"
        case "₹": "INR"
        case "US$": "USD"
        case "C$", "CA$": "CAD"
        case "A$", "AU$": "AUD"
        case "NZ$": "NZD"
        // Many countries have their own dollars.
        case "$": Locale.current.currencySymbol?.contains("$") == true ? nil : "USD"
        default: String(mark)
        }
    }

    // MARK: Dates

    /// "Annual, billed monthly" is monthly, and what stands behind a price is about that price.
    private static func cadence(in text: String, price: Price? = nil) -> Cadence? {
        let text = text.lowercased()
        let billed = text.firstMatch(of: /\b(?:billed|paid|charged) (.+)/).map { String($0.1) }
        return [billed, price.map { $0.rest.lowercased() }, text].lazy.compactMap(\.self).compactMap { BillingEmailParser.cadence(in: $0, subject: "") }.first
    }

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
