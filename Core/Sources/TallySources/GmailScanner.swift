import Foundation
import TallyCore

/// Finds billing emails in a Gmail account the person signed in to. Gmail does the
/// searching, so an email that has nothing to do with billing is never downloaded.
public struct GmailScanner: Sendable {
    private enum Key: Sendable {
        case lasting(clientID: String, key: String)
        case short(String)
    }

    private let key: Key
    private let session: URLSession
    /// How long to wait when Gmail wants fewer requests. It counts them by the minute.
    private let pauses: [Duration]

    /// `key` is what `GoogleSignIn` gave. Keep it in the Keychain.
    public init(clientID: String, key: String, session: URLSession = .privateSession) {
        self.init(key: .lasting(clientID: clientID, key: key), session: session)
    }

    init(clientID: String, key: String, session: URLSession, pauses: [Duration]) {
        self.init(key: .lasting(clientID: clientID, key: key), session: session, pauses: pauses)
    }

    init(access: String, session: URLSession) {
        self.init(key: .short(access), session: session)
    }

    private init(key: Key, session: URLSession, pauses: [Duration] = [.seconds(2), .seconds(5), .seconds(15), .seconds(30), .seconds(60)]) {
        self.key = key
        self.session = session
        self.pauses = pauses
    }

    private static let mostMessages = 4000

    public func scan(since start: Day, progress: @escaping @Sendable (MailScanner.Progress) -> Void = { _ in }) async throws -> MailScanner.Result {
        let access = try await access()
        let ids = try await search(Self.words(since: start), access: access)
        var result = MailScanner.Result()
        progress(MailScanner.Progress(read: 0, total: ids.count))
        for batch in ids.split(every: 8) {
            result.events += try await withThrowingTaskGroup(of: [BillingEvent].self) { group in
                for id in batch { group.addTask { try await events(in: id, access: access) } }
                return try await group.reduce(into: []) { $0 += $1 }
            }
            result.opened += batch.count
            progress(MailScanner.Progress(read: result.opened, total: ids.count))
        }
        return result
    }

    /// People discuss invoices; companies send them. So nothing from a personal address.
    /// And nothing huge, since Gmail only hands over an email whole.
    static func words(since start: Day) -> String {
        MailScanner.gmailSearch(since: start) + " smaller:5M" + BillingEmailParser.personalDomains.sorted().map { " -from:\($0)" }.joined()
    }

    private func events(in id: String, access: String) async throws -> [BillingEvent] {
        // It may have been deleted since the search.
        guard let message = try await get(Raw.self, "messages/\(id)", ["format": "raw", "fields": "raw,internalDate"], access: access), let data = Data(base64URL: message.raw) else { return [] }
        let received = Double(message.internalDate).map { Date(timeIntervalSince1970: $0 / 1000) }
        let email = MIMEMessage(data: Data(data.prefix(MailScanner.mostBytes)), receivedAt: received, trustedServer: MailProvider.gmail.trustedServer)
        return email.map(BillingEmailParser().events) ?? []
    }

    func address() async throws -> String {
        guard let profile = try await get(Profile.self, "profile", ["fields": "emailAddress"], access: access()) else { throw GoogleSignIn.Failure.unreadable }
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

    private func access() async throws -> String {
        switch key {
        case let .short(access): access
        case let .lasting(clientID, key): try await GoogleSignIn.access(clientID: clientID, key: key, session: session)
        }
    }

    /// Newest first, the way Gmail lists them.
    private func search(_ words: String, access: String) async throws -> [String] {
        var found: [String] = []
        var next: String?
        repeat {
            var query = ["q": words, "maxResults": "500", "fields": "messages/id,nextPageToken"]
            query["pageToken"] = next
            guard let page = try await get(Page.self, "messages", query, access: access) else { throw GoogleSignIn.Failure.unreadable }
            found += (page.messages ?? []).map(\.id)
            next = page.nextPageToken
        } while next != nil && found.count < Self.mostMessages
        return Array(found.prefix(Self.mostMessages))
    }

    /// Nothing when Gmail doesn't have it.
    private func get<Answer: Decodable>(_ type: Answer.Type, _ path: String, _ query: [String: String], access: String) async throws -> Answer? {
        guard let url = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/\(path)?\(GoogleSignIn.form(query))") else { throw GoogleSignIn.Failure.unreadable }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        for pause in pauses.map(Optional.some) + [nil] {
            let (data, response) = try await session.data(for: request, delegate: SameHostOnly())
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200:
                guard let answer = try? JSONDecoder().decode(type, from: data) else { throw GoogleSignIn.Failure.unreadable }
                return answer
            case 404: return nil
            case 401: throw GoogleSignIn.Failure.signedOut
            // Gmail also says "forbidden" when it means "slow down".
            case 403 where String(decoding: data, as: UTF8.self).contains("ateLimitExceeded") == false: throw GoogleSignIn.Failure.notAllowed
            case 403, 429, 500, 502, 503, 504:
                guard let pause else { throw GoogleSignIn.Failure.busy }
                try await Task.sleep(for: pause)
            default: throw GoogleSignIn.Failure.unreadable
            }
        }
        throw GoogleSignIn.Failure.busy
    }
}
