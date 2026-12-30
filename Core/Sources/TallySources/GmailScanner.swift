import Foundation
import TallyCore

/// Finds billing emails in a Gmail account the person signed in to. Gmail does the
/// searching, so only emails whose subject or sender looks like billing are downloaded.
public struct GmailScanner: Sendable {
    /// What one step of a check read.
    public struct Batch: Sendable {
        public let ids: [String]
        public let events: [BillingEvent]
    }

    private static let batchSize = 8
    /// Gmail hands over 100 emails a minute, and the searches count too.
    public static let perMinute = 96

    private let access: ShortKey
    private let session: URLSession
    /// How long to wait when Gmail wants fewer requests or the connection drops.
    private let pauses: [Duration]
    private let minute: Duration

    /// `key` is what `GoogleSignIn` gave. Keep it in the Keychain.
    public init(clientID: String, key: String, session: URLSession = .privateSession) {
        self.init(clientID: clientID, key: key, session: session, pauses: Self.pauses, minute: .seconds(60))
    }

    init(clientID: String, key: String, session: URLSession, pauses: [Duration], minute: Duration) {
        access = ShortKey { try await GoogleSignIn.access(clientID: clientID, key: key, session: session) }
        (self.session, self.pauses, self.minute) = (session, pauses, minute)
    }

    init(access: String, session: URLSession) {
        self.access = ShortKey { access }
        // Somebody is looking at a spinner.
        (self.session, pauses, minute) = (session, Array(Self.pauses.prefix(2)), .seconds(60))
    }

    private static let pauses: [Duration] = [.seconds(2), .seconds(5), .seconds(15), .seconds(30), .seconds(60)]

    /// Newest first, handing over each batch as it is read: a busy mailbox takes a while.
    /// `known` are the emails an earlier check had read before something cut it off.
    public func scan(
        since start: Day, skipping known: Set<String> = [], progress: @escaping @Sendable (MailScanner.Progress) -> Void = { _ in }, found: @Sendable (Batch) async throws -> Void
    ) async throws {
        let ids = try await search(Self.words(since: start))
        let new = ids.filter { known.contains($0) == false }
        var read = ids.count - new.count
        progress(MailScanner.Progress(read: read, total: ids.count))
        var starts: [ContinuousClock.Instant] = []
        for batch in new.split(every: Self.batchSize) {
            try await waitForTurn(after: starts)
            starts.append(.now)
            let events = try await withThrowingTaskGroup(of: [BillingEvent].self) { group in
                for id in batch { group.addTask { try await self.events(in: id) } }
                return try await group.reduce(into: []) { $0 += $1 }
            }
            try await found(Batch(ids: batch, events: events))
            read += batch.count
            progress(MailScanner.Progress(read: read, total: ids.count))
        }
    }

    /// Going faster than Gmail allows only gets requests refused, and those count too.
    /// The first few go at once, so there is something to see, and the rest evenly.
    private func waitForTurn(after starts: [ContinuousClock.Instant]) async throws {
        let batches = Self.perMinute / Self.batchSize
        if starts.count >= batches { try await Task.sleep(until: starts[starts.count - batches] + minute, clock: .continuous) }
        if starts.count >= 5, let last = starts.last { try await Task.sleep(until: last + minute / batches, clock: .continuous) }
    }

    /// People discuss invoices; companies send them. So nothing from a personal address, nor from
    /// the senders Tally ignores. And nothing huge, since Gmail only hands over an email whole.
    static func words(since start: Day) -> String {
        // Gmail takes a domain to mean everything under it, and these send their own bills from there.
        let people = BillingEmailParser.personalDomains.subtracting(["proton.me", "protonmail.com", "fastmail.com", "hey.com"])
        let ignored = BillingEmailParser.ignoredSenders.filter { $0.contains("@") && $0.hasSuffix(".com") }.map { $0.trimmingPrefix("@") }.map(String.init)
        return MailScanner.gmailSearch(since: start) + " smaller:5M" + (people.sorted() + ignored).map { " -from:\($0)" }.joined()
    }

    private func events(in id: String) async throws -> [BillingEvent] {
        // It may have been deleted since the search.
        guard let message = try await get(Raw.self, "messages/\(id)", ["format": "raw", "fields": "raw,internalDate"], isMidway: true), let data = Data(base64URL: message.raw) else { return [] }
        let received = Double(message.internalDate).map { Date(timeIntervalSince1970: $0 / 1000) }
        let email = MIMEMessage(data: Data(data.prefix(MailScanner.mostBytes)), receivedAt: received, trustedServer: MailProvider.gmail.trustedServer)
        return email.map(BillingEmailParser().events) ?? []
    }

    func address() async throws -> String {
        guard let profile = try await get(Profile.self, "profile", ["fields": "emailAddress"]) else { throw GoogleSignIn.Failure.unreadable }
        return profile.emailAddress
    }

    // MARK: Requests

    private struct Profile: Decodable { let emailAddress: String }

    private struct Page: Decodable {
        struct Hit: Decodable { let id: String }
        let messages: [Hit]?
        let nextPageToken: String?
    }

    private struct Raw: Decodable { let raw: String, internalDate: String }

    /// Newest first, the way Gmail lists them.
    private func search(_ words: String) async throws -> [String] {
        var found: [String] = []
        var next: String?
        repeat {
            var query = ["q": words, "maxResults": "500", "fields": "messages/id,nextPageToken"]
            query["pageToken"] = next
            guard let page = try await get(Page.self, "messages", query) else { throw GoogleSignIn.Failure.unreadable }
            found += (page.messages ?? []).map(\.id)
            next = page.nextPageToken
        } while next != nil
        return found
    }

    /// Nothing when Gmail doesn't have it.
    private func get<Answer: Decodable>(_ type: Answer.Type, _ path: String, _ query: [String: String], isMidway: Bool = false) async throws -> Answer? {
        guard let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/\(path)?\(GoogleSignIn.form(query))") else { throw GoogleSignIn.Failure.unreadable }
        var waits = pauses[...]
        var refused: String?
        while true {
            do {
                let key = try await access.value(after: refused)
                var request = URLRequest(url: url)
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                let (data, response) = try await session.data(for: request, delegate: SameHostOnly())
                switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
                case 200:
                    guard let answer = try? JSONDecoder().decode(type, from: data) else { throw GoogleSignIn.Failure.unreadable }
                    return answer
                case 404: return nil
                // A key lasts an hour, and a check can take longer.
                case 401 where refused == nil: refused = key
                case 401: throw GoogleSignIn.Failure.signedOut
                case 403: throw Self.refusal(data)
                case 429, 500...599: throw GoogleSignIn.Failure.busy
                default: throw GoogleSignIn.Failure.unreadable
                }
            } catch where Self.passes(error, isMidway: isMidway) {
                guard let pause = waits.popFirst() else { throw error }
                try await Task.sleep(for: pause)
            }
        }
    }

    private static func refusal(_ data: Data) -> GoogleSignIn.Failure {
        let text = String(decoding: data, as: UTF8.self)
        // Gmail also says "forbidden" when it means "slow down".
        if text.contains("xceeded") { return .busy }
        if text.contains("domainPolicy") { return .blocked }
        // Something is wrong with Tally's own account at Google. Signing in again wouldn't help.
        if text.contains("accessNotConfigured") { return .unreadable }
        return .notAllowed
    }

    /// Worth another try in a moment. A phone that was locked finds its connection gone, and a Mac
    /// that just woke has none yet. At the start of a check, being offline is told right away.
    private static func passes(_ error: any Error, isMidway: Bool) -> Bool {
        if error as? GoogleSignIn.Failure == .busy { return true }
        guard let code = (error as? URLError)?.code else { return false }
        return [.networkConnectionLost, .timedOut].contains(code) || isMidway && [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(code)
    }
}

/// What requests carry instead of the lasting key. Those that run side by side share it.
private actor ShortKey {
    private let fetch: @Sendable () async throws -> String
    private var key: String?
    private var fetching: Task<String, any Error>?

    init(fetch: @escaping @Sendable () async throws -> String) {
        self.fetch = fetch
    }

    /// A new one when Gmail `refused` the last.
    func value(after refused: String?) async throws -> String {
        if let key, key != refused { return key }
        if let fetching { return try await fetching.value }
        let task = Task { [fetch] in try await fetch() }
        fetching = task
        defer { fetching = nil }
        let new = try await task.value
        key = new
        return new
    }
}
