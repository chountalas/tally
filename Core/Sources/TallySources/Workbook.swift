import Compression
import Foundation

/// Just enough of the Excel format to read a bank export: the text and numbers
/// of each sheet. An `.xlsx` file is a zip of XML files.
enum Workbook {
    /// Goes through the sheets until one makes sense to `read`.
    static func firstSheet<Result>(in data: Data, read: ([[String]]) -> Result?) throws -> Result? {
        var files = try ZipArchive(data: data)
        let shared = try files.contents(of: "xl/sharedStrings.xml").map { SharedStrings.read($0) } ?? []
        let names = files.names.filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }.sorted { ($0.count, $0) < ($1.count, $1) }
        guard names.isEmpty == false else { throw StatementReader.Failure.unreadable }
        for name in names.prefix(12) {
            guard let sheet = try files.contents(of: name) else { continue }
            if let result = read(try SheetReader.read(sheet, shared: shared)) { return result }
        }
        return nil
    }
}

private struct ZipArchive {
    private struct Entry { let offset: Int, packed: Int, size: Int, method: Int }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]
    /// Unpacked bytes still allowed. A small file can claim to hold gigabytes.
    private var allowance = 150_000_000
    var names: [String] { Array(entries.keys) }

    /// Reads the directory at the end of the file. Every number comes from the
    /// file, so each one is checked before use.
    init(data: Data) throws {
        bytes = Array(data)
        guard let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1).first(where: { number($0, 4) == 0x0605_4B50 }),
              let count = number(end + 10, 2), var position = number(end + 16, 4) else { throw StatementReader.Failure.unreadable }
        for _ in 0..<count {
            guard number(position, 4) == 0x0201_4B50, let method = number(position + 10, 2), let packed = number(position + 20, 4), let size = number(position + 24, 4),
                  let nameLength = number(position + 28, 2), let extra = number(position + 30, 2), let comment = number(position + 32, 2), let offset = number(position + 42, 4),
                  position + 46 + nameLength <= bytes.count else { throw StatementReader.Failure.unreadable }
            let name = String(decoding: bytes[(position + 46)..<(position + 46 + nameLength)], as: UTF8.self)
            entries[name] = Entry(offset: offset, packed: packed, size: size, method: method)
            position += 46 + nameLength + extra + comment
        }
    }

    private func number(_ start: Int, _ length: Int) -> Int? {
        guard start >= 0, start + length <= bytes.count else { return nil }
        return (0..<length).reduce(0) { $0 | Int(bytes[start + $1]) << (8 * $1) }
    }

    mutating func contents(of name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        guard entry.size <= allowance, entry.packed <= allowance else { throw StatementReader.Failure.tooLarge }
        allowance -= max(entry.size, entry.packed)
        guard number(entry.offset, 4) == 0x0403_4B50, let nameLength = number(entry.offset + 26, 2), let extra = number(entry.offset + 28, 2) else {
            throw StatementReader.Failure.unreadable
        }
        let start = entry.offset + 30 + nameLength + extra
        guard start + entry.packed <= bytes.count, entry.size > 0 else { throw StatementReader.Failure.unreadable }
        if entry.method == 0 { return Data(bytes[start..<(start + entry.packed)]) }
        guard entry.method == 8 else { throw StatementReader.Failure.unreadable }
        // The output is never larger than the size the file declares.
        let output = [UInt8](unsafeUninitializedCapacity: entry.size) { buffer, written in
            written = bytes.withUnsafeBufferPointer { source in
                guard let from = source.baseAddress, let to = buffer.baseAddress else { return 0 }
                return compression_decode_buffer(to, entry.size, from + start, entry.packed, nil, COMPRESSION_ZLIB)
            }
        }
        guard output.count == entry.size else { throw StatementReader.Failure.unreadable }
        return Data(output)
    }
}

/// Text used by many cells is kept once, in its own file.
private final class SharedStrings: NSObject, XMLParserDelegate {
    private var items: [String] = []
    private var current = ""
    private var isInText = false
    private var isPhonetic = false

    static func read(_ data: Data) -> [String] {
        let reader = SharedStrings()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "si": current = ""
        case "rPh": isPhonetic = true
        case "t": isInText = isPhonetic == false
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        if isInText { current += text }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "si": items.append(current)
        case "rPh": isPhonetic = false
        case "t": isInText = false
        default: break
        }
    }
}

private final class SheetReader: NSObject, XMLParserDelegate {
    private static let mostCells = 5_000_000
    private var cells = 0
    /// Counts text every time it appears. One long shared text can fill a
    /// million cells and still make a tiny file.
    private var textBytes = 0
    private var isTooLarge: Bool { cells > Self.mostCells || textBytes > StatementReader.mostBytes }
    private let shared: [String]
    private var rows: [[String]] = []
    private var row: [String] = []
    private var column = 0
    private var isShared = false
    private var value = ""
    private var isInValue = false

    private init(shared: [String]) {
        self.shared = shared
    }

    static func read(_ data: Data, shared: [String]) throws -> [[String]] {
        let reader = SheetReader(shared: shared)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        guard reader.isTooLarge == false else { throw StatementReader.Failure.tooLarge }
        return reader.rows
    }

    /// "BC12" is column 54. Empty cells are left out of the file, so the
    /// reference is the only way to know where a value belongs.
    private static func index(of reference: String) -> Int? {
        let letters = reference.prefix { $0.isASCII && $0.isUppercase }
        guard letters.isEmpty == false, letters.count <= 3 else { return nil }
        return letters.reduce(0) { $0 * 26 + Int($1.asciiValue ?? 65) - 64 } - 1
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "row": (row, column) = ([], 0)
        case "c":
            column = attributes["r"].flatMap(Self.index(of:)) ?? row.count
            isShared = attributes["t"] == "s"
            value = ""
        case "v", "t": isInValue = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        if isInValue { value += text }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "v", "t": isInValue = false
        case "c":
            guard column < 200 else { return }
            cells += max(1, column - row.count + 1)
            let text = isShared ? Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? "" : value
            textBytes += text.utf8.count
            guard isTooLarge == false else { return parser.abortParsing() }
            while row.count < column { row.append("") }
            row.append(text)
        case "row": rows.append(row)
        default: break
        }
    }
}
