import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import TallyCore
@testable import TallySources

/// Answers instead of Google. Each test has its own, told apart by a header.
private final class FakeGoogle: URLProtocol, @unchecked Sendable {
    typealias Answer = @Sendable (_ path: String, _ fields: [String: String]) -> (Int, String)

    private static let answers = Mutex<[String: Answer]>([:])

    static func session(_ answer: @escaping Answer) -> URLSession {
        let id = UUID().uuidString
        answers.withLock { $0[id] = answer }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeGoogle.self]
        configuration.httpAdditionalHeaders = ["Test": id]
        return URLSession(configuration: configuration)
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let answer = Self.answers.withLock({ $0[request.value(forHTTPHeaderField: "Test") ?? ""] }) else { return }
        let (status, body) = answer(url.lastPathComponent, Self.fields(url.query(percentEncoded: true) ?? "").merging(Self.fields(sent)) { $1 }.merging(["Authorization": request.value(forHTTPHeaderField: "Authorization") ?? ""]) { $1 })
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        client?.urlProtocol(self, didReceive: response ?? URLResponse(), cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private var sent: String {
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var bytes = [UInt8](repeating: 0, count: 8192)
        let count = stream.read(&bytes, maxLength: bytes.count)
        return String(decoding: bytes.prefix(max(0, count)), as: UTF8.self)
    }

    static func fields(_ form: String) -> [String: String] {
        let items = URLComponents(string: "?\(form)")?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { $1 }
    }
}

private let clientID = "123-abc.apps.googleusercontent.com"
private let readOnly = "https://www.googleapis.com/auth/gmail.readonly"

private func email(_ id: String, headers: String = "Received: by 10.28.1.2 with SMTP id q5\nAuthentication-Results: mx.google.com; dmarc=pass header.from=netflix.com\n") -> String {
    let text = "\(headers)From: Netflix <info@account.netflix.com>\nSubject: Your Netflix receipt\nMessage-ID: <\(id)@netflix.com>\nContent-Type: text/plain\n\nYour monthly subscription renews automatically.\nTotal $17.99\n"
    return "{\"raw\": \"\(Data(text.utf8).base64URL)\", \"internalDate\": \"\(Int(Day(2026, 5, 17).date().timeIntervalSince1970) * 1000)\"}"
}

@Test func signingInWithGoogleGivesALastingKey() async throws {
    let google = GoogleSignIn(clientID: clientID)
    let asked = FakeGoogle.fields(try #require(google.page?.query(percentEncoded: true)))
    #expect(asked["scope"] == readOnly)
    #expect(asked["redirect_uri"] == "com.googleusercontent.apps.123-abc:/signed-in")
    let state = try #require(asked["state"])

    let session = FakeGoogle.session { path, fields in
        if path == "profile" { return (200, "{\"emailAddress\": \"sam@example.com\"}") }
        let proof = Data(SHA256.hash(data: Data(fields["code_verifier", default: ""].utf8))).base64URL
        guard fields["code"] == "4/one time", proof == asked["code_challenge"] else { return (400, "{\"error\": \"invalid_grant\"}") }
        return (200, "{\"access_token\": \"short\", \"refresh_token\": \"lasting\", \"scope\": \"\(readOnly)\"}")
    }
    let callback = try #require(URL(string: "com.googleusercontent.apps.123-abc:/signed-in?state=\(state)&code=4/one%20time"))
    let (address, key) = try await google.finish(callback, session: session)
    #expect(address == "sam@example.com")
    #expect(key == "lasting")
}

/// Any app or page can open a link with Tally's scheme.
@Test func onlyTheAnswerToItsOwnQuestionCounts() async throws {
    let google = GoogleSignIn(clientID: clientID)
    let session = FakeGoogle.session { _, _ in (200, "{\"access_token\": \"short\", \"refresh_token\": \"lasting\", \"scope\": \"\(readOnly)\"}") }
    for answer in ["code=1", "state=guess&code=1"] {
        let callback = try #require(URL(string: "com.googleusercontent.apps.123-abc:/signed-in?\(answer)"))
        await #expect(throws: GoogleSignIn.Failure.unreadable) { try await google.finish(callback, session: session) }
    }
}

@Test func leavingTheBoxForReadingMailEmptyIsNotEnough() async throws {
    let google = GoogleSignIn(clientID: clientID)
    let state = try #require(FakeGoogle.fields(google.page?.query(percentEncoded: true) ?? "")["state"])
    let session = FakeGoogle.session { _, _ in (200, "{\"access_token\": \"short\", \"refresh_token\": \"lasting\", \"scope\": \"openid\"}") }
    let callback = try #require(URL(string: "com.googleusercontent.apps.123-abc:/signed-in?state=\(state)&code=1"))
    await #expect(throws: GoogleSignIn.Failure.notAllowed) { try await google.finish(callback, session: session) }
}

private func scan(_ session: URLSession, pauses: [Duration] = [.zero], skipping known: Set<String> = []) async throws -> [GmailScanner.Batch] {
    let batches = Mutex<[GmailScanner.Batch]>([])
    try await GmailScanner(clientID: clientID, key: "lasting", session: session, pauses: pauses, minute: .zero).scan(since: Day(2026, 1, 1), skipping: known) { batch in
        batches.withLock { $0.append(batch) }
    }
    return batches.withLock { $0 }
}

/// The key Tally reads with lasts an hour, and a busy mailbox takes longer.
@Test func aLongCheckOutlivesItsKeyAndGoesOnWhereItStopped() async throws {
    let keys = Mutex(0)
    let asked = Mutex<[String]>([])
    let session = FakeGoogle.session { path, fields in
        switch path {
        case "token":
            let count = keys.withLock { count in
                count += 1
                return count
            }
            return (200, "{\"access_token\": \"key \(count)\"}")
        case "messages": return (200, "{\"messages\": [\((1...20).map { "{\"id\": \"\($0)\"}" }.joined(separator: ", "))]}")
        default:
            guard fields["Authorization"] != "Bearer key 1" else { return (401, "{}") }
            asked.withLock { $0.append(path) }
            return (200, email(path))
        }
    }
    let batches = try await scan(session, skipping: ["1", "2", "3"])
    #expect(batches.flatMap(\.ids) == (4...20).map(String.init))
    #expect(batches.flatMap(\.events).count == 17)
    #expect(asked.withLock { $0.count } == 17)
    // Requests that run side by side ask for one new key between them.
    #expect(keys.withLock { $0 } == 2)
}

/// Otherwise Google keeps a key that nobody has.
@Test func aSignInThatFailsHalfwayIsCanceledAtGoogle() async throws {
    let google = GoogleSignIn(clientID: clientID)
    let state = try #require(FakeGoogle.fields(google.page?.query(percentEncoded: true) ?? "")["state"])
    let canceled = Mutex<String?>(nil)
    let session = FakeGoogle.session { path, fields in
        if path == "revoke" { canceled.withLock { $0 = fields["token"] } }
        return path == "profile" ? (400, "{}") : (200, "{\"access_token\": \"short\", \"refresh_token\": \"lasting\", \"scope\": \"\(readOnly)\"}")
    }
    let callback = try #require(URL(string: "com.googleusercontent.apps.123-abc:/signed-in?state=\(state)&code=1"))
    await #expect(throws: GoogleSignIn.Failure.unreadable) { try await google.finish(callback, session: session) }
    #expect(canceled.withLock { $0 } == "lasting")
}

@Test func gmailGivesTheBillingEmailsOfEveryPage() async throws {
    let refusals = Mutex(2)
    let session = FakeGoogle.session { path, fields in
        switch path {
        case "token": return (200, "{\"access_token\": \"short\"}")
        case "messages": return (200, fields["pageToken"] == nil ? "{\"messages\": [{\"id\": \"a\"}, {\"id\": \"gone\"}], \"nextPageToken\": \"2\"}" : "{\"messages\": [{\"id\": \"b\"}]}")
        case "gone": return (404, "{}")
        case "a": return (200, email("a"))
        // Too many requests in a minute. Gmail has two ways to say it.
        default:
            let left = refusals.withLock { left in
                defer { left -= 1 }
                return left
            }
            if left == 2 { return (429, "{}") }
            if left == 1 { return (403, "{\"error\": {\"errors\": [{\"reason\": \"rateLimitExceeded\"}]}}") }
            return (200, email("b", headers: ""))
        }
    }
    let batches = try await scan(session, pauses: [.zero, .zero])
    #expect(batches.flatMap(\.ids) == ["a", "gone", "b"])
    let events = Dictionary(uniqueKeysWithValues: batches.flatMap(\.events).map { ($0.id, $0) })
    #expect(Set(events.keys) == ["a@netflix.com", "b@netflix.com"])
    #expect(events["a@netflix.com"]?.amount == Decimal(string: "17.99"))
    #expect(events["a@netflix.com"]?.isSenderVerified == true)
    #expect(events["b@netflix.com"]?.isSenderVerified == false)
}

@Test(arguments: [("token", 400, "{\"error\": \"invalid_grant\"}", GoogleSignIn.Failure.signedOut), ("messages", 403, "{}", .notAllowed), ("messages", 401, "{}", .signedOut),
                 ("messages", 403, "{\"error\": {\"errors\": [{\"reason\": \"domainPolicy\"}]}}", .blocked), ("messages", 503, "{}", .busy)])
func aProblemWithGmailIsNotAnEmptyMailbox(place: String, status: Int, body: String, failure: GoogleSignIn.Failure) async {
    let session = FakeGoogle.session { path, _ in path == place ? (status, body) : (200, "{\"access_token\": \"short\"}") }
    await #expect(throws: failure) { _ = try await scan(session) }
}
