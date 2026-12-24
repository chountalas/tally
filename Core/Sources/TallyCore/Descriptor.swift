import Foundation

/// A bank statement line, taken apart.
///
/// `RECURRING PAYMENT AUTHORIZED ON 12/03 PADDLE.NET* RAYCAST LONDON GBR` holds
/// three separate facts: the bank says it recurs, Paddle processed it, and the
/// business is Raycast. Most wrong answers in subscription detection start with
/// treating that line as one name.
public struct Descriptor: Sendable, Equatable {
    /// Readable business name with processor and location noise removed.
    public let name: String
    /// Stable grouping key for the business.
    public let key: String
    public let processor: Processor?
    /// The bank or merchant explicitly called this recurring.
    public let saysRecurring: Bool
    /// Looks like a purchase made in person.
    public let looksInPerson: Bool
    /// Upper-cased text the service catalog matches against.
    let searchText: String

    public enum Processor: String, Sendable, Codable {
        case apple, google, paypal, stripe, paddle, lemonSqueezy, fastSpring, gumroad
        case square, toast, shopify, clover, other

        /// Processors that mostly bill for software and memberships.
        var favoursSubscriptions: Bool {
            switch self {
            case .paddle, .lemonSqueezy, .fastSpring, .stripe: true
            default: false
            }
        }

        var isPointOfSale: Bool {
            switch self {
            case .square, .toast, .clover: true
            default: false
            }
        }
    }

    public init(_ raw: String, memo: String? = nil) {
        // Banks send a line or two. An email's sender can be any length.
        var text = " " + raw.prefix(300).uppercased()
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "’", with: "'") + " "
        let full = text + (memo.map { $0.prefix(300).uppercased() + " " } ?? "")

        saysRecurring = Self.recurringWords.contains { full.contains($0) }

        for pattern in Self.bankPrefixes {
            text = " " + text.trimmingCharacters(in: .whitespaces).replacing(pattern, with: "") + " "
        }

        var found: Processor?
        for (prefix, processor) in Self.processorPrefixes {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(prefix) else { continue }
            let rest = trimmed.dropFirst(prefix.count).drop { " *-".contains($0) }
            found = processor
            // `PAYPAL INST XFER` with nothing behind it keeps its own name.
            if rest.contains(where: \.isLetter) { text = " " + rest + " " }
            break
        }
        processor = found
        // `GOOGLE *YouTubePremium` is searched as both `GOOGLE …` and the rest.
        let prefix = found == .google ? " GOOGLE" : ""
        searchText = Self.squash(prefix + text + " " + (memo?.prefix(300).uppercased() ?? ""))

        let hasStoreNumber = Self.storeNumber.contains { text.firstMatch(of: $0) != nil }
        looksInPerson = (found?.isPointOfSale ?? false) || hasStoreNumber

        let cleaned = Self.clean(text)
        name = Self.titled(cleaned.isEmpty ? String(raw.prefix(300)).trimmingCharacters(in: .whitespaces) : cleaned)
        let tokens = cleaned.split(separator: " ").filter { $0.count > 1 || $0 == "X" }.prefix(3)
        key = tokens.isEmpty ? cleaned.lowercased() : tokens.joined(separator: " ").lowercased()
    }

    // MARK: Cleaning

    /// Collapses punctuation to single spaces so `NETFLIX.COM` and
    /// `NETFLIX*COM` match the same way.
    static func squash(_ text: String) -> String {
        var result = " "
        for character in text {
            if character.isLetter || character.isNumber || character == "+" || character == "&" {
                result.append(character)
            } else if result.last != " " {
                result.append(" ")
            }
        }
        return result.last == " " ? result : result + " "
    }

    private static func clean(_ text: String) -> String {
        var value = text
        for pattern in noise { value = value.replacing(pattern, with: " ") }
        var tokens = squash(value).split(separator: " ").map(String.init)

        // Drop trailing location: `SAN FRANCISCO CA`, `LONDON GBR`, `TORONTO ON`.
        let length = tokens.count
        if tokens.count > 1, let last = tokens.last, countryCodes.contains(last) { tokens.removeLast() }
        if tokens.count > 1, let last = tokens.last, regionCodes.contains(last) { tokens.removeLast() }
        if tokens.count < length {
            for city in cities where tokens.count > city.count && Array(tokens.suffix(city.count)) == city
                && tokens[tokens.count - city.count - 1] != "OF" {
                tokens.removeLast(city.count)
                break
            }
        }
        // Reference codes mix letters and digits: `2K4LL0QJ3`.
        tokens = tokens.enumerated().filter { index, token in
            let digits = token.filter(\.isNumber).count
            if digits == 0 { return true }
            if index == 0 { return token.contains(where: \.isLetter) }
            return token.count <= 3 && token.contains(where: \.isLetter)
        }.map(\.element)
        while tokens.count > 1, let last = tokens.last, trailingFiller.contains(last) { tokens.removeLast() }
        return tokens.joined(separator: " ")
    }

    private static func titled(_ text: String) -> String {
        text.split(separator: " ").enumerated().map { index, word -> String in
            // Initials like AT&T and H&R.
            if keepUpper.contains(String(word)) || (word.count <= 4 && word.contains("&")) { return String(word) }
            if index > 0, ["AND", "OF", "THE", "FOR"].contains(word) { return word.lowercased() }
            return word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    // MARK: Vocabulary

    private static let recurringWords = [
        "RECURRING", "SUBSCRIPTION", "SUBSCR", "MEMBERSHIP", "MEMB DUES", "MONTHLY", "ANNUAL PLAN",
        "PREMIUM", "AUTOPAY SUB", "RENEWAL", " YEARLY", "/MO ", " MEMBER FEE"
    ]

    /// Compiled once. The patterns are literals, so a failure is a typo that
    /// the first test run catches.
    private static func patterns(_ sources: String...) -> [Regex<AnyRegexOutput>] {
        sources.compactMap { try? Regex($0) }
    }

    nonisolated(unsafe) private static let bankPrefixes = patterns(
        #"^(RECURRING|PURCHASE|BILL|CARD|ACH|DEBIT|VISA|MASTERCARD|MC)?\s*(PAYMENT|PURCHASE|DEBIT|PMT)?\s*AUTHORIZED ON \d{2}/\d{2}\s+"#,
        #"^(CHECKCARD|CHECK CARD|DBT CRD|POS|DEBIT CARD|VISA DEBIT|INTERAC|CONTACTLESS INTERAC|ONLINE BANKING|RECURRING|CREDIT CARD)\s+(PURCHASE|DEBIT|PAYMENT|PUR)?\s*(-\s*)?\d{0,4}\s*(?=[A-Z])"#,
        #"^(WEB|ACH|TEL|PPD) AUTHORIZED PMT\s*"#,
        #"^(APLPAY|APPLE PAY|GPAY|GOOGLE PAY)\s+"#,
        #"^(PREAUTHORIZED|PRE-AUTHORIZED|PRE AUTHORIZED) (DEBIT|PAYMENT)\s*"#,
        #"^(ACH|EFT|PAP|PAD|MISC)\s+(DEBIT|PAYMENT|WITHDRAWAL|PURCHASE)\s*"#
    )

    private static let processorPrefixes: [(String, Processor)] = [
        ("APPLE.COM/BILL", .apple), ("APPLE.COM BILL", .apple), ("APL*APPLE", .apple), ("APL* ITUNES", .apple),
        ("APL*ITUNES", .apple), ("ITUNES.COM/BILL", .apple), ("APPLE SERVICES", .apple),
        ("GOOGLE *", .google), ("GOOGLE*", .google), ("GOOGLE PLAY", .google),
        ("PAYPAL INST XFER", .paypal), ("PAYPAL *", .paypal), ("PAYPAL*", .paypal), ("PP*", .paypal), ("PAYPAL", .paypal),
        ("PADDLE.NET*", .paddle), ("PADDLE.NET *", .paddle), ("PADDLE.COM*", .paddle), ("PADDLE *", .paddle), ("PADDLE.NET", .paddle),
        ("LEMSQZY*", .lemonSqueezy), ("LEMSQZY *", .lemonSqueezy), ("LEMONSQUEEZY", .lemonSqueezy), ("LEMON SQUEEZY", .lemonSqueezy),
        ("FS *", .fastSpring), ("FS*", .fastSpring), ("FSPRG", .fastSpring), ("FASTSPRING", .fastSpring), ("BRIGHT MARKET", .fastSpring),
        ("GUMROAD.COM*", .gumroad), ("GUMROAD*", .gumroad), ("GUMROAD", .gumroad),
        ("DP* DODOPAY_", .paddle), ("DP* DODOPAY", .paddle), ("DODOPAY", .paddle), ("POLAR* ", .paddle), ("CREEM.IO*", .paddle),
        ("STRIPE*", .stripe), ("STRIPE *", .stripe),
        ("SQ *", .square), ("SQ*", .square), ("GOSQ.COM", .square),
        ("TST*", .toast), ("TST *", .toast), ("CLV*", .clover),
        ("SP * ", .shopify), ("SP *", .shopify), ("SP ", .shopify), ("SHOPIFY*", .shopify),
        ("PY *", .other), ("CKO*", .other), ("WL *", .other), ("WL*", .other), ("2CO.COM*", .other),
        ("DRI*", .other), ("BLS*", .other), ("XSOLLA *", .other), ("LINK.COM*", .other), ("WPY*", .other)
    ]

    nonisolated(unsafe) private static let storeNumber = patterns(
        #"#\s?\d{2,}\s"#, #"\bSTORE \d+"#, #"\s\d{4,5}\s+[A-Z ]+ [A-Z]{2}\s*$"#
    )
    nonisolated(unsafe) private static let noise = patterns(
        #"\+?1?[-. ]?\(?\d{3}\)?[-. ]\d{3}[-. ]?\d{4}"#, #"\b\d{3}-\d{7}\b"#,
        #"\bG\.CO/\S+"#, #"\bHTTPS?\S+"#, #"\bWWW\."#, #"[A-Z0-9.]+@\S+"#,
        #"#\S+"#, #"\bX{2,}\d+"#, #"\b\d{2}/\d{2}(/\d{2,4})?\b"#,
        #"\.(COM|NET|ORG|IO|AI|APP|CO|TV|FM|SO|DEV|GG|ME|CA|UK|EU|US)(/\S*)?\b"#
    )

    private static let trailingFiller: Set<String> = [
        "INC", "LLC", "LTD", "CORP", "CO", "PBC", "GMBH", "BV", "LIMITED", "COM", "BILL", "US", "USA", "CA", "INTL",
        "INTERNATIONAL", "PAYMENT", "PAYMENTS", "RECURRING", "SUBSCRIPTION", "SUBSCRIPTIONS", "SUBSCR", "SUB",
        "PURCHASE", "HELP", "SUPPORT", "WEB", "ONLINE", "AUTOPAY", "PMT", "ID", "THE", "MONTHLY", "ANNUAL", "INVOICE",
        "WEBRECURRING", "WEBPAY"
    ]
    private static let keepUpper: Set<String> = [
        "AWS", "HBO", "NYT", "WSJ", "VPN", "TV", "AI", "IBM", "AAA", "AMC", "ESPN", "NBA", "NFL", "MLB", "BBC", "CBC", "DAZN", "YMCA", "X", "USPS", "ATT", "NHL"
    ]
    private static let countryCodes: Set<String> = [
        "USA", "GBR", "CAN", "IRL", "NLD", "DEU", "FRA", "AUS", "SWE", "LUX", "SGP", "CYP", "EST", "ISR", "CHE", "GB", "IE", "NL", "SE"
    ]
    private static let regionCodes: Set<String> = [
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "DC", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA",
        "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX",
        "UT", "VT", "VA", "WA", "WV", "WI", "WY", "AB", "BC", "MB", "NB", "NL", "NS", "ON", "PE", "QC", "SK"
    ]
    private static let cities: [[String]] = [
        "SAN FRANCISCO", "NEW YORK", "LOS ANGELES", "PALO ALTO", "MOUNTAIN VIEW", "SAN JOSE", "MENLO PARK", "LOS GATOS", "SANTA MONICA",
        "SAN DIEGO", "SAN MATEO", "REDWOOD CITY", "CUPERTINO", "SEATTLE", "BELLEVUE", "REDMOND", "AUSTIN", "DALLAS", "HOUSTON", "DENVER",
        "BOULDER", "CHICAGO", "BOSTON", "CAMBRIDGE", "BROOKLYN", "ATLANTA", "MIAMI", "PORTLAND", "PHOENIX", "LAS VEGAS", "SALT LAKE CITY",
        "BOISE", "MERIDIAN", "WILMINGTON", "TORONTO", "VANCOUVER", "CALGARY", "EDMONTON", "MONTREAL", "OTTAWA", "HALIFAX", "WINNIPEG",
        "OAKLAND", "BERKELEY", "PHILADELPHIA", "PITTSBURGH", "WASHINGTON", "NASHVILLE", "MINNEAPOLIS", "DETROIT", "CHARLOTTE",
        "LONDON", "DUBLIN", "AMSTERDAM", "BERLIN", "PARIS", "STOCKHOLM", "SYDNEY", "MELBOURNE", "SINGAPORE", "LUXEMBOURG", "ZURICH", "LIMASSOL",
        "NICOSIA", "TALLINN", "TEL AVIV"
    ].map { $0.split(separator: " ").map(String.init) }
}
