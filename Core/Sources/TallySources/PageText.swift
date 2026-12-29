import CoreGraphics
import Foundation
import PDFKit
import Vision

/// The words on a page, line by line, the way a person reads across it.
enum PageText {
    private struct Piece {
        let text: String
        let box: CGRect
    }

    private static let mostPages = 80
    private static let mostLines = 10_000
    /// Enough for 80 scanned pages. More takes long and says nothing.
    private static let mostPixels = 400_000_000

    /// A page without text in it is a scan, and gets read as a picture.
    static func lines(inPDF data: Data) async throws -> [String] {
        guard let document = PDFDocument(data: data), document.isLocked == false else { throw StatementReader.Failure.unreadable }
        // Leaving out the rest would look as if that was all.
        guard document.pageCount <= mostPages else { throw StatementReader.Failure.tooLarge }
        var lines: [String] = []
        var pixels = 0
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let pieces = page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine().map { Piece(text: $0.string ?? "", box: $0.bounds(for: page)) } ?? []
            if pieces.reduce(0, { $0 + $1.text.count(where: \.isLetter) }) > 20 {
                lines += joined(pieces)
            } else if let picture = autoreleasepool(invoking: { picture(of: page) }) {
                pixels += picture.width * picture.height
                guard pixels <= mostPixels else { throw StatementReader.Failure.tooLarge }
                lines += try await self.lines(in: picture)
            }
            guard lines.count <= mostLines else { throw StatementReader.Failure.tooLarge }
        }
        return lines
    }

    static func lines(in picture: CGImage) async throws -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // It would turn "HLU*HULU" into words.
        request.usesLanguageCorrection = false
        let size = CGSize(width: picture.width, height: picture.height)
        return joined(try await request.perform(on: picture).compactMap { found in
            found.topCandidates(1).first.map { Piece(text: $0.string, box: found.boundingBox.toImageCoordinates(size, origin: .lowerLeft)) }
        })
    }

    private static func picture(of page: PDFPage) -> CGImage? {
        // A page that was scanned sideways says how far to turn it.
        let bounds = page.rotation % 180 == 0 ? page.bounds(for: .cropBox).size : CGSize(width: page.bounds(for: .cropBox).height, height: page.bounds(for: .cropBox).width)
        // Around 200 dots to the inch, enough for small print.
        let scale = min(2.8, 4000 / max(bounds.width, bounds.height, 1))
        // Grey, since the text reader holds on to every page and color takes four times the memory.
        guard let context = CGContext(
            data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }

    /// A table's columns come as separate pieces. The ones at one height are one line.
    private static func joined(_ pieces: [Piece]) -> [String] {
        var lines: [[Piece]] = []
        for piece in pieces.filter({ $0.text.contains { $0.isWhitespace == false } }).sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = lines.last?.first, abs(first.box.midY - piece.box.midY) < min(first.box.height, piece.box.height) * 0.5 {
                lines[lines.count - 1].append(piece)
            } else {
                lines.append([piece])
            }
        }
        return lines.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}

public extension StatementReader {
    /// A statement made for printing.
    static func readPDF(_ data: Data) async throws -> Statement {
        guard data.count <= mostBytes else { throw Failure.tooLarge }
        return try statement(from: try PrintedStatement(lines: try await PageText.lines(inPDF: data)))
    }

    internal static func statement(from printed: PrintedStatement) throws -> Statement {
        // One that is mostly guesswork is better left out.
        guard printed.hasCharges, printed.unreadable <= printed.entries.count else { throw Failure.noCharges }
        let currency = AmountStyle(samples: printed.entries.map(\.sign)).currency
        var counts: [String: Int] = [:]
        return Statement(charges: printed.entries.map { entry in
            charge(
                day: entry.day, amount: entry.amount, currency: entry.currency.isEmpty ? currency : entry.currency, descriptor: entry.text,
                memo: nil, category: nil, account: "", counts: &counts
            )
        }, unreadable: printed.unreadable)
    }
}
