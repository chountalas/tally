import Foundation
import TallyCore

/// Where a mailbox lives and how its owner gets an app password for it.
public struct MailProvider: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let host: String
    public let appPasswordURL: URL?
    /// The domain that signs this provider's checks on incoming senders.
    let trustedServer: String?

    public static let gmail = MailProvider(
        id: "gmail", name: "Gmail", host: "imap.gmail.com",
        appPasswordURL: URL(string: "https://myaccount.google.com/apppasswords"), trustedServer: "google.com"
    )
    public static let iCloud = MailProvider(
        id: "icloud", name: "iCloud Mail", host: "imap.mail.me.com",
        appPasswordURL: URL(string: "https://account.apple.com/account/manage"), trustedServer: "icloud.com"
    )
    public static let yahoo = MailProvider(
        id: "yahoo", name: "Yahoo Mail", host: "imap.mail.yahoo.com",
        appPasswordURL: URL(string: "https://login.yahoo.com/account/security"), trustedServer: "yahoo.com"
    )
    public static let fastmail = MailProvider(
        id: "fastmail", name: "Fastmail", host: "imap.fastmail.com",
        appPasswordURL: URL(string: "https://app.fastmail.com/settings/security/apps"), trustedServer: "messagingengine.com"
    )

    public static let all = [gmail, iCloud, yahoo, fastmail]

    /// A server Tally knows nothing about. Its mail can raise questions, but a
    /// matching bank charge has to confirm them.
    public static func other(host: String) -> MailProvider {
        MailProvider(id: "other", name: host, host: host, appPasswordURL: nil, trustedServer: nil)
    }

    /// The provider an address obviously belongs to.
    public static func matching(_ address: String) -> MailProvider? {
        switch address.lowercased().split(separator: "@").last {
        case "gmail.com", "googlemail.com": gmail
        case "icloud.com", "me.com", "mac.com": iCloud
        case "yahoo.com", "ymail.com", "rocketmail.com": yahoo
        case "fastmail.com", "fastmail.fm": fastmail
        default: nil
        }
    }
}

/// Finds billing emails in a mailbox. Bodies are read in memory, turned into
/// `BillingEvent` facts and thrown away.
public struct MailScanner: Sendable {
    public struct Progress: Sendable, Equatable {
        public let read: Int
        public let total: Int
    }

    public struct Result: Sendable, Equatable {
        public var events: [BillingEvent] = []
        /// Emails opened, out of the ones whose subject looked like billing.
        public var opened = 0
    }

    private let provider: MailProvider
    private let address: String
    private let password: String
    private let connect: @Sendable () -> any ByteStream

    public init(provider: MailProvider, address: String, password: String) {
        self.init(provider: provider, address: address, password: password) { NetworkStream(host: provider.host) }
    }

    init(provider: MailProvider, address: String, password: String, connect: @escaping @Sendable () -> any ByteStream) {
        self.provider = provider
        self.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // Google shows app passwords in groups of four; the spaces aren't part of it.
        self.password = provider.id == "other" ? password : password.filter { $0.isWhitespace == false }
        self.connect = connect
    }

    /// Signs in and out again, to test a password before saving it.
    public func checkSignIn() async throws {
        let session = IMAPSession(stream: connect())
        defer { session.close() }
        try await session.open()
        try await session.signIn(user: address, password: password)
        await session.signOut()
    }

    public func scan(since start: Day, progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> Result {
        let session = IMAPSession(stream: connect())
        defer { session.close() }
        try await session.open()
        try await session.signIn(user: address, password: password)

        let parser = BillingEmailParser()
        let criteria = await session.capabilities.contains("X-GM-EXT-1") ? Self.gmailCriteria(since: start) : Self.standardCriteria(since: start)
        var result = Result()
        var total = 0
        for (index, mailbox) in Self.worthSearching(try await session.mailboxes()).enumerated() {
            do {
                try await session.examine(mailbox)
            } catch MailFailure.serverSaid where index > 0 {
                // A locked archive is no reason to lose the inbox.
                continue
            }
            let hits = try await session.search(criteria).sorted(by: >).prefix(Self.mostMessages)

            // Subjects first, so the body of an ordinary email is never downloaded.
            var billing: [Int] = []
            for batch in Array(hits).split(every: 200) {
                billing += try await session.fetch(batch, section: "[HEADER.FIELDS (FROM SUBJECT)]").compactMap { message in
                    MIMEMessage(data: message.data).flatMap { parser.isWorthOpening(subject: $0.subject, sender: $0.senderAddress) ? message.uid : nil }
                }
            }
            total += billing.count
            progress(Progress(read: result.opened, total: total))

            for batch in billing.sorted(by: >).split(every: 12) {
                for message in try await session.fetch(batch, section: "[]<0.\(Self.mostBytes)>") {
                    result.opened += 1
                    guard let email = MIMEMessage(data: message.data, receivedAt: message.receivedAt, trustedServer: provider.trustedServer) else { continue }
                    result.events += parser.events(in: email)
                }
                progress(Progress(read: result.opened, total: total))
            }
        }
        await session.signOut()
        return result
    }

    // MARK: Searching

    private static let mostMessages = 4000
    /// Receipts put the facts near the top; the rest is footer and pictures.
    static let mostBytes = 160_000

    /// One folder holding everything if there is one, otherwise the inbox and archive.
    static func worthSearching(_ mailboxes: [(name: String, attributes: String)]) -> [String] {
        if let everything = mailboxes.first(where: { $0.attributes.contains("\\all") }) { return [everything.name] }
        let archives = mailboxes.filter { $0.attributes.contains("\\archive") || $0.name.lowercased() == "archive" }
        return ["INBOX"] + archives.map(\.name)
    }

    /// At least one word from everything the parser recognises in a subject.
    static let subjectWords = [
        "receipt", "invoice", "subscription", "subscribing", "subscribed", "renew", "renewal", "renews", "renewing", "renewed", "membership", "trial", "payment", "billing", "charge", "charged",
        "price", "canceled", "cancelled", "cancellation", "expiring", "expired", "plan", "order", "thanks", "paid", "ended", "sorry", "pricing"
    ]

    /// The same choice for emails that are already on the Mac, with no server to do the searching.
    static func isWanted(subject: String, sender: String) -> Bool {
        let subject = " " + subject.lowercased()
        let domain = sender.split(separator: "@").last.map(String.init) ?? ""
        guard subjectStems.contains(where: subject.contains) || BillingEmailParser.billingSenders.contains(where: { domain == $0 || domain.hasSuffix("." + $0) }) else { return false }
        return BillingEmailParser().isWorthOpening(subject: subject.trimmingCharacters(in: .whitespaces), sender: sender)
    }

    /// Searching for "renew" also finds "renewal".
    private static let subjectStems = subjectWords.filter { word in subjectWords.contains { $0 != word && word.contains($0) } == false }
        // "Recommended" ends in "ended".
        .map { $0 == "ended" ? " ended" : $0 }

    /// Gmail's own search matches whole words and is far quicker than IMAP's.
    static func gmailCriteria(since start: Day) -> String {
        "X-GM-RAW \"\(gmailSearch(since: start))\""
    }

    static func gmailSearch(since start: Day) -> String {
        let (year, month, day) = start.components
        let senders = BillingEmailParser.billingSenders.map { "from:\($0)" }.joined(separator: " OR ")
        return "after:\(year)/\(month)/\(day) (subject:(\(subjectWords.joined(separator: " OR "))) OR \(senders)) -from:me -in:chats"
    }

    static func standardCriteria(since start: Day) -> String {
        let (year, month, day) = start.components
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let terms = subjectStems.map { "SUBJECT \"\($0)\"" } + BillingEmailParser.billingSenders.map { "FROM \"\($0)\"" }
        return "SINCE \(day)-\(months[month - 1])-\(year) " + String(repeating: "OR ", count: terms.count - 1) + terms.joined(separator: " ")
    }
}

extension Array {
    func split(every size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
