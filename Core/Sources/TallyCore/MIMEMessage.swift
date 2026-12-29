import Foundation

/// The few parts of an email Tally reads: who sent it, when, and its text.
public struct MIMEMessage: Sendable {
    public let messageID: String
    public let senderName: String
    public let senderAddress: String
    public let subject: String
    public let date: Date?
    public let lines: [String]
    /// The receiving mail server confirmed the message came from the sender's
    /// domain. Without this, "From" is only a claim.
    public let isAuthenticated: Bool

    public init(
        messageID: String, senderName: String, senderAddress: String, subject: String, date: Date?, lines: [String], isAuthenticated: Bool
    ) {
        self.messageID = messageID
        self.senderName = senderName
        self.senderAddress = senderAddress
        self.subject = subject
        self.date = date
        self.lines = lines
        self.isAuthenticated = isAuthenticated
    }

    /// `receivedAt` is the mail server's own clock, which a sender can't fake.
    /// `trustedServer` is the domain of the server that delivers this mailbox,
    /// such as `google.com`. Without it no sender counts as confirmed, because
    /// anyone can write a header that says they passed.
    public init?(data: Data, receivedAt: Date? = nil, trustedServer: String? = nil) {
        let part = Part(data)
        guard part.headers.isEmpty == false else { return nil }
        let sender = Self.address(from: part.headers["from"] ?? "")
        // Both are saved and searched, and a sender can make them any length.
        senderName = String(sender.name.prefix(120))
        senderAddress = sender.address
        subject = String(Self.decodeWords(part.headers["subject"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        date = receivedAt ?? part.headers["date"].flatMap(Self.date(from:))
        let id = (part.headers["message-id"] ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\r\n"))
        // Some senders leave it out. Two such emails are still two emails.
        messageID = id.isEmpty ? "\(senderAddress)|\(date?.timeIntervalSince1970 ?? 0)|\(subject)" : id
        isAuthenticated = trustedServer.map { server in
            (server != "google.com" || Self.isDeliveredByGoogle(part.headers["received"] ?? ""))
                && Self.passesAuthentication(part.verdicts, sender: sender.address, trustedServer: server)
        } ?? false

        let leaves = part.leaves(depth: 0)
        if let html = leaves.first(where: { $0.contentType.hasPrefix("text/html") }) {
            lines = PlainText.lines(fromHTML: html.text)
        } else if let plain = leaves.first(where: { $0.contentType.hasPrefix("text/plain") }) {
            lines = PlainText.lines(fromPlain: plain.text)
        } else {
            lines = []
        }
    }

    /// Whether anything says it checked the sender. The sender may have written it.
    public static func isChecked(_ data: Data) -> Bool {
        Part(data).verdicts.isEmpty == false
    }

    // MARK: Parts

    private struct Part {
        let headers: [String: String]
        /// Every `Authentication-Results` header above the next hop, topmost first,
        /// with its folded lines still apart.
        let verdicts: [String]
        let body: Data

        init(_ data: Data) {
            let separators = [Data("\r\n\r\n".utf8), Data("\n\n".utf8)]
            let split = separators.compactMap { data.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
            let head = split.map { data[data.startIndex..<$0.lowerBound] } ?? data[...]
            body = split.map { Data(data[$0.upperBound...]) } ?? Data()

            var headers: [String: String] = [:]
            var verdicts: [String] = []
            var isPastVerdicts = false
            var current: String?
            let text = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) ?? ""
            // Only real line breaks: Swift also counts U+2028 and friends, which
            // would let a sender start a header in the middle of another.
            for line in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
                // One scalar at a time: a mark right after a colon makes one character with it.
                let scalars = line.unicodeScalars
                if scalars.first == " " || scalars.first == "\t" {
                    let more = line.trimmingCharacters(in: .whitespaces)
                    if current == Self.verdictHeader { verdicts[verdicts.count - 1] += "\n" + more } else if let current { headers[current, default: ""] += " " + more }
                } else if let colon = scalars.firstIndex(of: ":") {
                    let name = String(scalars[..<colon]).lowercased()
                    let value = String(scalars[scalars.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    if name == "received", verdicts.isEmpty == false { isPastVerdicts = true }
                    if name == Self.verdictHeader {
                        // Below the first hop the sender could have written it,
                        // folded lines included.
                        if isPastVerdicts == false { verdicts.append(value) }
                        current = isPastVerdicts ? nil : name
                    } else if name == "from", headers[name] != nil {
                        // Mail apps disagree about which of two senders to show.
                        headers[name] = ""
                        current = nil
                    } else if headers[name] == nil {
                        // The first occurrence wins; later copies come from relays.
                        headers[name] = value
                        current = name
                    } else {
                        current = nil
                    }
                } else {
                    // Not a header. What is folded under it must not join the
                    // one above, which may be the server's verdict.
                    current = nil
                }
            }
            self.headers = headers
            self.verdicts = verdicts
        }

        private static let verdictHeader = "authentication-results"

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
                var clean = body.filter { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 43 || $0 == 47 }
                // Restore the padding the filter drops. One stray character is
                // the tail of a cut-off fetch and carries no whole byte.
                if clean.count % 4 == 1 { clean.removeLast() }
                clean.append(contentsOf: repeatElement(UInt8(ascii: "="), count: (4 - clean.count % 4) % 4))
                decoded = Data(base64Encoded: clean) ?? Data()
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
            return ("", singleAddress(header))
        }
        let name = header[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        // `victim@bank.com, <x@scam.com>` is two senders, and mail apps disagree
        // about which one to show.
        guard header[header.index(after: close)...].allSatisfy(\.isWhitespace) else { return ("", "") }
        let isQuoted = header.trimmingCharacters(in: .whitespaces).hasPrefix("\"")
        guard isQuoted || header[..<open].contains(where: { $0 == "," || $0 == "@" }) == false else { return ("", "") }
        return (decodeWords(name), singleAddress(header[header.index(after: open)..<close]))
    }

    private static func singleAddress(_ text: some StringProtocol) -> String {
        let address = text.trimmingCharacters(in: .whitespaces).lowercased()
        return address.wholeMatch(of: /[a-z0-9.!#$%&'*+\/=?^_`{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+/) == nil ? "" : address
    }

    /// Google's last step puts a `Received` line on top, from a private address (`2002:a…`
    /// is one starting with 10). An email moved into Gmail from another account has that
    /// account's line there instead, and its sender may have written a verdict for Google.
    private static func isDeliveredByGoogle(_ received: String) -> Bool {
        received.prefixMatch(of: #/by (?:2002:a[0-9a-f]{2}:[0-9a-f:]+|10(?:\.[0-9]{1,3}){3}) with SMTP id /#) != nil
    }

    /// Reads the verdict the receiving server wrote: DMARC passed, or a DKIM
    /// signature by the sender's own domain did.
    static func passesAuthentication(_ headers: [String], sender: String, trustedServer: String) -> Bool {
        guard let domain = sender.split(separator: "@").last.map(String.init) else { return false }
        func covers(_ other: String?) -> Bool {
            guard let other else { return false }
            return domain == other || domain.hasSuffix("." + other) || other.hasSuffix("." + domain)
        }
        let verdicts = headers.map { Verdict(trustedServer == "google.com" ? linesByGoogle(in: $0) : $0) }
        guard let first = verdicts.first, first.isFrom(trustedServer) else { return false }
        // iCloud (`dmarc.icloud.com; dmarc=pass`) and Fastmail spread their checks
        // over several headers. Everyone else writes a single one.
        let own = ["icloud.com", "messagingengine.com"].contains(trustedServer) ? verdicts.filter { $0.isFrom(trustedServer) } : [first]
        let dmarc = own.flatMap { $0.results(for: "dmarc") }
        // Two verdicts mean the sender planted one of them.
        guard dmarc.count <= 1 else { return false }
        if let result = dmarc.first, result.value == "pass" || result.value == "fail" {
            return result.value == "pass" && covers(result.property("header.from"))
        }
        return first.results(for: "dkim").contains { result in
            result.value == "pass" && covers((result.property("header.d") ?? result.property("header.i"))?.split(separator: "@").last.map(String.init))
        }
    }

    /// Google puts nothing between its verdict and the sender's first line, which
    /// is folded into the verdict when it starts with a space. Google writes one
    /// result a line and ends all but the last with ";", so what follows that one,
    /// or has more on a line, isn't Google's.
    private static func linesByGoogle(in verdict: String) -> String {
        let end = UInt8(ascii: ";")
        var own: [Substring] = []
        for line in verdict.split(separator: "\n") {
            if let last = own.last {
                guard last.utf8.last == end else { break }
                guard line.utf8.dropLast().contains(end) == false else { return "" }
            }
            own.append(line)
        }
        return own.joined(separator: "\n")
    }

    /// One `Authentication-Results` header, split the way RFC 8601 lays it out.
    /// Loose searching would let a sender hide `dmarc=pass` inside an address.
    private struct Verdict {
        struct Result {
            let value: Substring
            let properties: [Substring]

            func property(_ name: String) -> String? {
                properties.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
            }
        }

        let server: Substring
        private let parts: [[Substring]]

        init(_ header: String) {
            let sections = Self.topLevel(header).split(separator: ";").map { $0.replacing(/\ *= */, with: "=").split(separator: " ") }
            server = sections.first?.first ?? ""
            parts = Array(sections.dropFirst())
        }

        /// The header without its comments and quoted values, which can hold
        /// anything the sender likes. Read one scalar at a time, because quotes
        /// inside comments (and the reverse) mean nothing. A header that ends in
        /// the middle of either is not worth trusting, and neither is one with
        /// anything but plain text left: servers disagree on what an odd space is.
        /// A value that runs into either keeps a "(", because it is only the start
        /// of what the server checked: `header.d=bank.example(.scam.example`.
        private static func topLevel(_ header: String) -> String {
            var result = String.UnicodeScalarView()
            func markCut() {
                if let last = result.last, last != " ", last != ";" { result.append("(") }
            }
            var isQuoted = false
            var commentDepth = 0
            var isEscaped = false
            for scalar in header.lowercased().unicodeScalars {
                if isEscaped {
                    isEscaped = false
                } else if scalar == "\\", isQuoted || commentDepth > 0 {
                    isEscaped = true
                } else if isQuoted {
                    isQuoted = scalar != "\""
                } else if scalar == "(" {
                    if commentDepth == 0 { markCut() }
                    commentDepth += 1
                } else if commentDepth > 0 {
                    commentDepth -= scalar == ")" ? 1 : 0
                } else if scalar == "\"" {
                    markCut()
                    isQuoted = true
                } else if scalar == " " || scalar == "\t" || scalar == "\n" {
                    // One is enough. Thousands in a row take the pattern above a minute.
                    if result.last != " " { result.append(" ") }
                } else {
                    result.append(scalar)
                }
            }
            let isPlain = result.allSatisfy { (" "..."~").contains($0) }
            return isPlain && isQuoted == false && commentDepth == 0 ? String(result) : ""
        }

        func isFrom(_ owner: String) -> Bool {
            server == owner || server.hasSuffix("." + owner)
        }

        /// Only a result that opens its section counts.
        func results(for method: String) -> [Result] {
            parts.compactMap { words in
                guard let first = words.first, first.hasPrefix(method + "=") else { return nil }
                // Yahoo writes `dmarc=pass(p=REJECT)`.
                return Result(value: first.dropFirst(method.count + 1).prefix { $0 != "(" }, properties: Array(words.dropFirst()))
            }
        }
    }

    static func date(from header: String) -> Date? {
        let text = String(header.prefix(80)).replacing(/\s*\(.*\)\s*$/, with: "").replacing(/^\w{3},\s*/, with: "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
