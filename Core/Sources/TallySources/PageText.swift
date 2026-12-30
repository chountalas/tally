import Foundation
import PDFKit

/// The words on a page, line by line, the way a person reads across it.
enum PageText {
    struct Piece {
        let text: String
        let box: CGRect
    }

    private static let mostPages = 80
    private static let mostLines = 10_000
    /// Several times what 80 full pages of a statement hold.
    private static let mostLetters = 600_000

    static func lines(inPDF data: Data) throws -> [String] {
        guard let document = PDFDocument(data: data), document.isLocked == false else { throw StatementReader.Failure.unreadable }
        // Leaving out the rest would look as if that was all.
        guard document.pageCount <= mostPages else { throw StatementReader.Failure.tooLarge }
        var lines: [String] = []
        var letters = 0
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            letters += page.numberOfCharacters
            guard letters <= mostLetters else { throw StatementReader.Failure.tooLarge }
            lines += joined(page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine().map { Piece(text: $0.string ?? "", box: $0.bounds(for: page)) } ?? []) + [""]
            guard lines.count <= mostLines else { throw StatementReader.Failure.tooLarge }
        }
        // A scan, or a photo.
        guard letters > 0 else { throw StatementReader.Failure.noText }
        return lines
    }

    /// A table's columns come as separate pieces. The ones at one height are one line.
    static func rows(_ pieces: [Piece]) -> [[Piece]] {
        var lines: [[Piece]] = []
        for piece in pieces.filter({ $0.text.contains { $0.isWhitespace == false } }).sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = lines.last?.first, abs(first.box.midY - piece.box.midY) < min(first.box.height, piece.box.height) * 0.5 {
                lines[lines.count - 1].append(piece)
            } else {
                lines.append([piece])
            }
        }
        return lines.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    private static func joined(_ pieces: [Piece]) -> [String] {
        // An empty line where there is a gap, since what comes after it is about something else.
        var last: CGRect?
        return rows(pieces).flatMap { line -> [String] in
            defer { last = line.first?.box }
            let isApart = last.flatMap { last in line.first.map { last.midY - $0.box.midY > max(last.height, $0.box.height) * 2.2 } } ?? false
            return (isApart ? [""] : []) + [line.map(\.text).joined(separator: " ")]
        }
    }
}

public extension StatementReader {
    /// A statement made for printing.
    static func readPDF(_ data: Data) async throws -> Statement {
        guard data.count <= mostBytes else { throw Failure.tooLarge }
        return try statement(from: PrintedStatement(lines: PageText.lines(inPDF: data)))
    }

    internal static func statement(from printed: PrintedStatement) throws -> Statement {
        // One that is mostly guesswork is better left out.
        guard printed.hasCharges, printed.unreadable <= printed.entries.count else { throw Failure.noCharges }
        var counts: [String: Int] = [:]
        return Statement(charges: printed.entries.map { entry in
            charge(
                day: entry.day, amount: entry.amount, currency: entry.currency.isEmpty ? AmountStyle(samples: [entry.sign]).currency : entry.currency,
                descriptor: entry.text, memo: entry.memo.isEmpty ? nil : entry.memo, category: nil, account: "", counts: &counts
            )
        }, unreadable: printed.unreadable, isWhole: printed.isWhole)
    }
}
