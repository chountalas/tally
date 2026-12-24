import Foundation

/// Turns an HTML email into the lines a person would read.
public enum PlainText {
    public static func lines(fromHTML html: String) -> [String] {
        var output = ""
        output.reserveCapacity(html.count / 4)
        var skipping: String?
        var index = html.startIndex
        while index < html.endIndex {
            let character = html[index]
            guard character == "<" else {
                if skipping == nil { output.append(character.isNewline ? " " : character) }
                index = html.index(after: index)
                continue
            }
            if html[index...].hasPrefix("<!--") {
                index = html.range(of: "-->", range: index..<html.endIndex)?.upperBound ?? html.endIndex
                continue
            }
            guard let close = html[index...].firstIndex(of: ">") else { break }
            let tag = html[html.index(after: index)..<close].prefix(24).lowercased()
            let isClosing = tag.hasPrefix("/")
            let name = String(tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber })
            index = html.index(after: close)
            if let skipped = skipping {
                if isClosing, name == skipped { skipping = nil }
                continue
            }
            if isClosing == false, ["style", "script", "head", "title"].contains(name) {
                skipping = name
            } else if blockTags.contains(name) {
                output.append("\n")
            } else if name == "td" || name == "th" {
                output.append("\n")
            }
        }
        return lines(fromPlain: decodeEntities(output))
    }

    public static func lines(fromPlain text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let visible = String(String.UnicodeScalarView(line.unicodeScalars.filter { invisible.contains($0.value) == false }))
            let collapsed = visible.split { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" || $0 == "\u{2007}" || $0 == "\u{202F}" }
                .joined(separator: " ")
            return collapsed.isEmpty ? nil : collapsed
        }
    }

    /// Zero-width padding that senders use to fill inbox previews.
    private static let invisible: Set<UInt32> = [0x034F, 0x00AD, 0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF, 0x061C, 0x200E, 0x200F]

    private static let blockTags: Set<String> = [
        "p", "div", "br", "tr", "table", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "section", "article", "blockquote", "center", "tbody"
    ]

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "zwnj": "", "zwj": "", "shy": "", "rsquo": "’", "lsquo": "‘",
        "ldquo": "“", "rdquo": "”", "ndash": "–", "mdash": "—", "hellip": "…", "euro": "€", "pound": "£", "yen": "¥", "copy": "©", "reg": "®",
        "trade": "™", "bull": "•", "middot": "·", "times": "×", "dollar": "$"
    ]

    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var rest = text[...]
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            let tail = rest[rest.index(after: start)...]
            guard let end = tail.prefix(10).firstIndex(of: ";") else {
                result.append("&")
                rest = tail
                continue
            }
            let name = tail[..<end]
            if let value = entities[String(name)] {
                result += value
            } else if name.hasPrefix("#x") || name.hasPrefix("#X"), let code = UInt32(name.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(code) {
                result.unicodeScalars.append(scalar)
            } else if name.hasPrefix("#"), let code = UInt32(name.dropFirst()), let scalar = Unicode.Scalar(code) {
                result.unicodeScalars.append(scalar)
            } else {
                result += "&" + name + ";"
            }
            rest = tail[tail.index(after: end)...]
        }
        return result + rest
    }
}
