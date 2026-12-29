import CoreGraphics

/// The words on a page, line by line, the way a person reads across it.
enum PageText {
    struct Piece {
        let text: String
        let box: CGRect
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
}
