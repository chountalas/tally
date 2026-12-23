import Foundation

/// The few parts of an email Tally reads: who sent it, when, and its text.
public struct MIMEMessage: Sendable {
    public let messageID: String
    public let senderName: String
    public let senderAddress: String
    public let subject: String
    public let date: Date?
    public let lines: [String]

    public init(messageID: String, senderName: String, senderAddress: String, subject: String, date: Date?, lines: [String]) {
        self.messageID = messageID
        self.senderName = senderName
        self.senderAddress = senderAddress
        self.subject = subject
        self.date = date
        self.lines = lines
    }

    /// `receivedAt` is the mail server's own clock, which a sender can't fake.
    public init?(data: Data, receivedAt: Date? = nil) {
        let part = Part(data)
        guard part.headers.isEmpty == false else { return nil }
        let sender = Self.address(from: part.headers["from"] ?? "")
        senderName = sender.name
        senderAddress = sender.address
        subject = Self.decodeWords(part.headers["subject"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        messageID = (part.headers["message-id"] ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\r\n"))
        date = receivedAt ?? part.headers["date"].flatMap(Self.date(from:))

        let leaves = part.leaves(depth: 0)
        if let html = leaves.first(where: { $0.contentType.hasPrefix("text/html") }) {
            lines = PlainText.lines(fromHTML: html.text)
        } else if let plain = leaves.first(where: { $0.contentType.hasPrefix("text/plain") }) {
            lines = PlainText.lines(fromPlain: plain.text)
        } else {
            lines = []
        }
    }

    // MARK: Parts

    private struct Part {
        let headers: [String: String]
        let body: Data

        init(_ data: Data) {
            let separators = [Data("\r\n\r\n".utf8), Data("\n\n".utf8)]
            let split = separators.compactMap { data.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
            let head = split.map { data[data.startIndex..<$0.lowerBound] } ?? data[...]
            body = split.map { Data(data[$0.upperBound...]) } ?? Data()

            var headers: [String: String] = [:]
            var current: String?
            let text = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) ?? ""
            for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
                if line.first == " " || line.first == "\t" {
                    if let current { headers[current, default: ""] += " " + line.trimmingCharacters(in: .whitespaces) }
                } else if let colon = line.firstIndex(of: ":") {
                    let name = line[..<colon].lowercased()
                    // The first occurrence wins; later copies come from relays.
                    if headers[name] == nil {
                        headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        current = name
                    } else {
                        current = nil
                    }
                }
            }
            self.headers = headers
        }

        var contentType: String { (headers["content-type"] ?? "text/plain").lowercased() }

        func leaves(depth: Int) -> [Part] {
            guard contentType.hasPrefix("multipart/"), depth < 6, let boundary = parameter("boundary") else { return [self] }
            let marker = Data("--\(boundary)".utf8)
            var parts: [Part] = []
            var start: Data.Index?
            var search = body.startIndex..<body.endIndex
            while let range = body.range(of: marker, in: search) {
                if let start { parts.append(Part(Data(body[start..<range.lowerBound].drop { $0 == 13 || $0 == 10 }))) }
                start = range.upperBound
                search = range.upperBound..<body.endIndex
            }
            // A size-limited fetch can cut a message before its last boundary.
            if let start, body.endIndex - start > 8 { parts.append(Part(Data(body[start...].drop { $0 == 13 || $0 == 10 }))) }
            return parts.flatMap { $0.leaves(depth: depth + 1) }
        }

        var text: String {
            let decoded: Data
            switch headers["content-transfer-encoding"]?.lowercased().trimmingCharacters(in: .whitespaces) {
            case "base64":
                let clean = body.filter { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 43 || $0 == 47 }
                decoded = Data(base64Encoded: clean.prefix(clean.count / 4 * 4)) ?? Data()
            case "quoted-printable":
                decoded = MIMEMessage.quotedPrintable(body)
            default:
                decoded = body
            }
            return MIMEMessage.string(decoded, charset: parameter("charset") ?? "utf-8")
        }

        private func parameter(_ name: String) -> String? {
            guard let header = headers["content-type"], let range = header.range(of: name + "=", options: .caseInsensitive) else { return nil }
            let value = header[range.upperBound...]
            if value.first == "\"" { return String(value.dropFirst().prefix { $0 != "\"" }) }
            return String(value.prefix { $0 != ";" && $0.isWhitespace == false })
        }
    }

    // MARK: Decoding

    static func quotedPrintable(_ data: Data, underscoreIsSpace: Bool = false) -> Data {
        var result = Data(capacity: data.count)
        let bytes = [UInt8](data)
        var index = 0
        func hex(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: byte - 48
            case 65...70: byte - 55
            case 97...102: byte - 87
            default: nil
            }
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 61 {
                if index + 1 < bytes.count, bytes[index + 1] == 10 { index += 2; continue }
                if index + 2 < bytes.count {
                    if bytes[index + 1] == 13, bytes[index + 2] == 10 { index += 3; continue }
                    if let high = hex(bytes[index + 1]), let low = hex(bytes[index + 2]) {
                        result.append(high << 4 | low)
                        index += 3
                        continue
                    }
                }
            }
            result.append(underscoreIsSpace && byte == 95 ? 32 : byte)
            index += 1
        }
        return result
    }

    static func string(_ data: Data, charset: String) -> String {
        let name = charset.lowercased()
        if name != "utf-8", name != "us-ascii" {
            let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if encoding != kCFStringEncodingInvalidId,
               let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))) {
                return text
            }
        }
        // Tolerates a multi-byte character cut in half by a partial fetch.
        return String(decoding: data, as: UTF8.self)
    }

    /// `=?UTF-8?Q?Caf=C3=A9?=` → `Café`
    static func decodeWords(_ text: String) -> String {
        guard text.contains("=?") else { return text }
        var result = ""
        var rest = text[...]
        var lastWasEncoded = false
        while let start = rest.range(of: "=?") {
            let before = rest[..<start.lowerBound]
            // Whitespace between two encoded words is not part of the text.
            if lastWasEncoded == false || before.contains(where: { $0.isWhitespace == false }) { result += before }
            let fields = rest[start.upperBound...].split(separator: "?", maxSplits: 3, omittingEmptySubsequences: false)
            guard fields.count == 4, fields[3].hasPrefix("=") else {
                result += "=?"
                rest = rest[start.upperBound...]
                lastWasEncoded = false
                continue
            }
            let payload = Data(fields[2].utf8)
            let bytes = fields[1].lowercased() == "b"
                ? Data(base64Encoded: payload, options: .ignoreUnknownCharacters) ?? Data()
                : quotedPrintable(payload, underscoreIsSpace: true)
            result += string(bytes, charset: String(fields[0]))
            rest = fields[3].dropFirst()
            lastWasEncoded = true
        }
        return result + rest
    }

    /// Finds the address before decoding anything, so an encoded display name
    /// can't smuggle in a second address. Ambiguous headers yield no address.
    static func address(from header: String) -> (name: String, address: String) {
        guard header.count(where: { $0 == "<" }) <= 1 else { return ("", "") }
        guard let open = header.lastIndex(of: "<"), let close = header.lastIndex(of: ">"), open < close else {
            return ("", header.trimmingCharacters(in: .whitespaces).lowercased())
        }
        let name = header[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        return (decodeWords(name), header[header.index(after: open)..<close].lowercased())
    }

    static func date(from header: String) -> Date? {
        let text = header.replacing(/\s*\(.*\)\s*$/, with: "").replacing(/^\w{3},\s*/, with: "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
