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

    /// A page without text in it is a scan, and gets read as a picture.
    static func lines(inPDF data: Data) async throws -> [String] {
        guard let document = PDFDocument(data: data), document.isLocked == false else { throw StatementReader.Failure.unreadable }
        // Leaving out the rest would look as if that was all.
        guard document.pageCount <= mostPages else { throw StatementReader.Failure.tooLarge }
        var lines: [String] = []
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let pieces = page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine().map { Piece(text: $0.string ?? "", box: $0.bounds(for: page)) } ?? []
            if pieces.reduce(0, { $0 + $1.text.count(where: \.isLetter) }) > 20 {
                lines += joined(pieces)
            } else if let picture = picture(of: page) {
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
        guard let context = CGContext(
            data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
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
        let printed = PrintedStatement(lines: try await PageText.lines(inPDF: data))
        // One that is mostly guesswork is better left out.
        guard printed.charges > 0, printed.unreadable < printed.rows.count else { throw Failure.noCharges }
        var statement = try read(rows: printed.rows)
        statement.unreadable += printed.unreadable
        return statement
    }
}
