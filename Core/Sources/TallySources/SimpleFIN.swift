import Foundation
import TallyCore

/// Reads bank transactions through SimpleFIN Bridge. The person signs in to
/// their bank on SimpleFIN's site and gives Tally a read-only token, so there
/// is no Tally server and Tally never sees a bank password.
public struct SimpleFINClient: Sendable {
    public struct Account: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let bank: String
    }

    public struct Snapshot: Sendable, Equatable {
        public var accounts: [Account] = []
        public var charges: [Charge] = []
        /// What the bank or bridge asked to show the person, such as "sign in again".
        public var notices: [String] = []
        /// Every account answered for every day asked about. When not, ask for
        /// the same days again next time, or the gap stays for good. A row Tally
        /// can't read doesn't count, since it would come back the same way.
        public var isComplete = true
    }

    public enum Failure: LocalizedError, Equatable {
        case badToken, tokenUsed, accessRemoved, needsPayment, busy, unreadable

        public var errorDescription: String? {
            switch self {
            case .badToken: "That doesn’t look like a SimpleFIN setup token. Copy the whole token and try again."
            case .tokenUsed:
                "This token was already used. If that wasn’t you, turn it off on SimpleFIN’s site. Then create a new token and paste it here."
            case .accessRemoved: "SimpleFIN no longer gives Tally access. Create a new token to reconnect."
            case .needsPayment: "SimpleFIN says your subscription there needs attention."
            case .busy: "SimpleFIN is busy or has had enough requests for today. Try again later."
            case .unreadable: "SimpleFIN sent something Tally couldn’t read. Try again later."
            }
        }
    }

    /// Where a person creates a setup token.
    public static let signUpURL = URL(string: "https://bridge.simplefin.org/simplefin/create")

    /// SimpleFIN refuses more than 90 days at once and warns above 45.
    static let longestRange = 45

    private let accessURL: URL
    private let session: URLSession

    /// `accessURL` holds a user name and password. Keep it in the Keychain.
    public init(accessURL: URL, session: URLSession = .privateSession) {
        self.accessURL = accessURL
        self.session = session
    }

    /// Trades a one-time setup token for a lasting access URL.
    public static func claim(setupToken: String, session: URLSession = .privateSession) async throws -> URL {
        let compact = setupToken.filter { $0.isWhitespace == false }
        guard let data = Data(base64Encoded: compact), let url = secureURL(data) else { throw Failure.badToken }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data()
        let (body, response) = try await session.data(for: request, delegate: SameHostOnly())
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 402: throw Failure.needsPayment
        case 403, 404, 410: throw Failure.tokenUsed
        case 429, 500...: throw Failure.busy
        default: throw Failure.badToken
        }
        guard let access = secureURL(body), access.user() != nil, access.password() != nil else { throw Failure.unreadable }
        return access
    }

    private static func secureURL(_ data: Data) -> URL? {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host() != nil else { return nil }
        return url
    }

    /// Money out and refunds between two days, oldest first.
    public func snapshot(from start: Day, through end: Day) async throws -> Snapshot {
        var result = Snapshot()
        var seen: Set<String> = []
        // Newest first: if the daily limit cuts in, the useful part is in hand.
        var upper = end.adding(days: 1)
        while upper > start {
            let lower = max(start, upper.adding(days: -Self.longestRange))
            let page: Snapshot
            do {
                page = try await fetch(from: lower, to: upper)
            } catch Failure.busy where result.accounts.isEmpty == false {
                result.notices.append("Some older history is still missing. It will load on the next update.")
                result.isComplete = false
                break
            }
            if result.accounts.isEmpty { result.accounts = page.accounts }
            result.charges += page.charges.filter { seen.insert($0.id).inserted }
            result.notices += page.notices.filter { result.notices.contains($0) == false }
            if page.isComplete == false { result.isComplete = false }
            upper = lower
        }
        result.charges.sort { ($0.day, $0.id) < ($1.day, $1.id) }
        return result
    }

    private func fetch(from start: Day, to end: Day) async throws -> Snapshot {
        guard var parts = URLComponents(url: accessURL.appending(path: "accounts"), resolvingAgainstBaseURL: false),
              let user = parts.user, let password = parts.password else { throw Failure.accessRemoved }
        (parts.user, parts.password) = (nil, nil)
        parts.queryItems = [
            URLQueryItem(name: "version", value: "2"),
            URLQueryItem(name: "start-date", value: "\(start.number * 86_400)"),
            URLQueryItem(name: "end-date", value: "\(end.number * 86_400)")
        ]
        guard let url = parts.url, url.scheme == "https" else { throw Failure.accessRemoved }
        var request = URLRequest(url: url)
        request.setValue("Basic " + Data("\(user):\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        let (body, response) = try await session.data(for: request, delegate: SameHostOnly())
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return try Self.decode(body)
        case 401, 403: throw Failure.accessRemoved
        case 402: throw Failure.needsPayment
        default: throw Failure.busy
        }
    }

    // MARK: Decoding

    static func decode(_ data: Data) throws -> Snapshot {
        guard let set = try? JSONDecoder().decode(AccountSet.self, from: data) else { throw Failure.unreadable }
        let banks = Dictionary((set.connections ?? []).map { ($0.connID, $0.name) }) { first, _ in first }
        var result = Snapshot()
        let problems = set.errlist?.map(\.msg) ?? set.errors ?? []
        result.notices = problems.map(clean).filter { $0.isEmpty == false }
        result.isComplete = problems.isEmpty
        var unreadable = 0
        for account in set.accounts {
            let bank = account.connID.flatMap { banks[$0] } ?? account.connName ?? account.org?.name ?? ""
            result.accounts.append(Account(id: account.id, name: clean(account.name), bank: clean(bank)))
            // Anything longer than an ISO code is points or miles, not money.
            guard account.currency.count == 3 else { continue }
            let transactions = account.transactions ?? []
            result.charges += transactions.compactMap(\.value).compactMap { charge($0, in: account) }
            unreadable += transactions.count { $0.value == nil }
        }
        if unreadable > 0 { result.notices.append("\(unreadable) \(unreadable == 1 ? "transaction" : "transactions") arrived in a form Tally can’t read.") }
        return result
    }

    private static func charge(_ transaction: AccountSet.Transaction, in account: AccountSet.Account) -> Charge? {
        let time = [transaction.transactedAt, transaction.posted].compactMap(\.self).first { (1..<latestTime).contains($0) }
        guard transaction.pending != true, let time, let amount = Decimal(string: transaction.amount, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        let payee = transaction.payee.flatMap { $0.isEmpty || $0 == transaction.description ? nil : $0 }
        return Charge(
            id: "simplefin:\(account.id):\(transaction.id)",
            day: day(at: time),
            amount: -amount,
            currency: account.currency.uppercased(),
            descriptor: transaction.description,
            memo: payee ?? transaction.memo,
            bankCategory: transaction.mcc.flatMap { businessTypes[$0] },
            account: account.id
        )
    }

    /// Banks that only know the date send midnight or noon UTC. Reading that in
    /// local time could land on the day before.
    static func day(at time: Double) -> Day {
        time.truncatingRemainder(dividingBy: 43_200) == 0 ? Day(number: Int(time / 86_400)) : Day(Date(timeIntervalSince1970: time))
    }

    /// The year 2100. Anything later is a mistake, and too large a number
    /// would not fit a day count.
    private static let latestTime = 4_102_444_800.0

    /// The card networks' own business codes, where they hint at a subscription
    /// or clearly rule one out.
    private static let businessTypes = [
        "4899": "Streaming and cable", "5815": "Digital media", "5816": "Digital games", "5817": "Digital apps", "5818": "Digital goods",
        "5968": "Subscription", "5734": "Software", "7372": "Software", "7997": "Membership club",
        "5411": "Groceries", "5412": "Groceries", "5499": "Groceries", "5541": "Gas", "5542": "Gas", "5812": "Restaurant", "5813": "Restaurant", "5814": "Restaurant",
        "4111": "Travel", "4121": "Travel", "6011": "ATM"
    ]

    /// The bridge passes on text from banks, so it is shown as plain text only.
    static func clean(_ text: String) -> String {
        let plain = String(text.prefix(2000)).replacing(/<[^>]*>/, with: "").filter { $0.isNewline == false }
        let visible = String(String.UnicodeScalarView(plain.unicodeScalars.filter { $0.properties.generalCategory != .control && $0.properties.generalCategory != .format }))
        return String(visible.trimmingCharacters(in: .whitespaces).prefix(240))
    }

    private struct AccountSet: Decodable {
        struct Problem: Decodable { let msg: String }

        struct Connection: Decodable {
            let connID: String
            let name: String
            enum CodingKeys: String, CodingKey { case connID = "conn_id", name }
        }

        struct Organization: Decodable { let name: String? }

        /// One odd item costs itself, not everything sent along with it.
        struct Readable<Value: Decodable>: Decodable {
            let value: Value?
            init(from decoder: any Decoder) { value = try? Value(from: decoder) }
        }

        struct Transaction: Decodable {
            let id: String
            let posted: Double?
            let transactedAt: Double?
            let amount: String
            let description: String
            let payee: String?
            let memo: String?
            let mcc: String?
            let pending: Bool?
            enum CodingKeys: String, CodingKey { case id, posted, amount, description, payee, memo, mcc, pending, transactedAt = "transacted_at" }
        }

        struct Account: Decodable {
            let id: String
            let name: String
            let connID: String?
            let connName: String?
            let org: Organization?
            let currency: String
            let transactions: [Readable<Transaction>]?
            enum CodingKeys: String, CodingKey { case id, name, org, currency, transactions, connID = "conn_id", connName = "conn_name" }
        }

        let errlist: [Problem]?
        let errors: [String]?
        let connections: [Connection]?
        let accounts: [Account]
    }
}

/// Keeps credentials from following a redirect to another site.
final class SameHostOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url, url.scheme == "https", url.host() == task.originalRequest?.url?.host() else { return nil }
        var next = request
        next.setValue(task.originalRequest?.value(forHTTPHeaderField: "Authorization"), forHTTPHeaderField: "Authorization")
        return next
    }
}

public extension URLSession {
    /// Leaves no bank data in caches or cookies on disk.
    static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()
}
