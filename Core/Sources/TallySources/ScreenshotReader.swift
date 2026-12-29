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
    public let amount: Decimal?
    public let cadence: Cadence
    public let nextDay: Day?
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

    public static func read(_ data: Data, today: Day = .today()) async throws -> [SeenSubscription] {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: mostPixels
        ] as CFDictionary
        guard data.count <= StatementReader.mostBytes, let source = CGImageSourceCreateWithData(data as CFData, nil),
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
        let listed = renewing(in: rows, today: today)
        var names: Set<String> = []
        return (listed.isEmpty ? priced(in: rows) : listed).filter { names.insert($0.name.lowercased()).inserted }
    }

    /// The App Store and Google Play write a name, then the plan, then "Renews January 12".
    private static func renewing(in rows: [[PageText.Piece]], today: Day) -> [SeenSubscription] {
        var found: [SeenSubscription] = []
        var start = 0
        for (index, row) in rows.enumerated() {
            guard let status = row.first(where: { $0.text.prefixMatch(of: /(?i)(?:auto-?)?(renews|next (?:payment|billing|charge)|expire[sd]|ended|cancell?ed)\b/) != nil }) else { continue }
            defer { start = index + 1 }
            // Those that expire were cancelled already.
            guard let match = status.text.prefixMatch(of: /(?i)(?:auto-?)?(?:renews|next (?:payment|billing|charge))(?: date)?:?(?: on)? ?/) else { continue }

            // Headings stand to the left of the names, or further away. The words in an icon are to the left too.
            let aligned = { (row: [PageText.Piece]) in row.filter { $0.box.minX > status.box.minX - status.box.height } }
            var lines = [aligned(row)]
            for line in rows[start..<index].map(aligned).filter({ $0.isEmpty == false }).suffix(3).reversed() {
                guard let above = line.first, let below = lines.first?.first, above.box.minY - below.box.maxY < below.box.height * 1.2 else { break }
                lines.insert(line, at: 0)
            }
            guard lines.count > 1, let name = lines.first?.first?.text.trimmingCharacters(in: .whitespaces), name.contains(where: \.isLetter) else { continue }
            let words = lines.joined().map(\.text).joined(separator: " ")
            let service = ServiceCatalog.standard.service(typed: name)
            found.append(SeenSubscription(
                name: service?.name ?? name, serviceID: service?.id, amount: amount(in: words), cadence: cadence(in: words),
                nextDay: nextDay(in: status.text[match.range.upperBound...], today: today)
            ))
        }
        return found
    }

    /// Anything else, such as a list of charges: the services Tally knows, with a price beside them.
    private static func priced(in rows: [[PageText.Piece]]) -> [SeenSubscription] {
        rows.compactMap { row in
            let words = row.map(\.text).joined(separator: " ")
            guard let amount = amount(in: words), let service = ServiceCatalog.standard.service(matching: Descriptor(words)),
                  service.kind == .subscription, service.isGeneric == false else { return nil }
            return SeenSubscription(name: service.name, serviceID: service.id, amount: amount, cadence: cadence(in: words), nextDay: nil)
        }
    }

    private static func amount(in text: String) -> Decimal? {
        text.firstMatch(of: /(\d{1,4})[.,](\d{2})(?!\d)/).flatMap { Decimal(string: "\($0.1).\($0.2)") }
    }

    private static func cadence(in text: String) -> Cadence {
        let text = text.lowercased()
        if text.contains(/\b(3|three)[ -]months?\b|quarter/) { return .quarterly }
        if text.contains(/\b(6|six)[ -]months?\b/) { return .semiannual }
        if text.contains(/\b(annual|annually|yearly|year|yr|12[ -]months?)\b/) { return .annual }
        return text.contains(/\b(weekly|week|wk)\b/) ? .weekly : .monthly
    }

    /// Without a year it means the next time that day comes round.
    private static func nextDay(in text: Substring, today: Day) -> Day? {
        // 1/2 the way the person's own country writes it.
        let isDayFirst = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current)?.first == "d"
        guard let date = PrintedDate(leading: text, isDayFirst: isDayFirst) else { return nil }
        if let year = date.year { return date.day(in: year) }
        return [0, 1].lazy.compactMap { date.day(in: today.components.year + $0) }.first { $0 >= today }
    }
}
