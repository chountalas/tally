import Foundation
import Testing
@testable import TallyCore
@testable import TallySources

/// A mail server that answers from a script and splits its bytes awkwardly,
/// as a real network does.
private final class ScriptedStream: ByteStream, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting = Data("* OK ready\r\n".utf8)
    private(set) var commands: [String] = []
    private let answer: (String) -> String

    init(answer: @escaping (String) -> String) {
        self.answer = answer
    }

    func send(_ data: Data) async throws {
        lock.withLock {
            let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
            let (tag, command) = (line.prefix { $0 != " " }, String(line.drop { $0 != " " }.dropFirst()))
            commands.append(command)
            waiting.append(Data((answer(command) + "\(tag) OK done\r\n").utf8))
        }
    }

    func receive() async throws -> Data {
        try lock.withLock {
            guard waiting.isEmpty == false else { throw MailFailure.unreachable }
            defer { waiting = Data(waiting.dropFirst(7)) }
            return Data(waiting.prefix(7))
        }
    }

    func close() {}
}

private let receipt = """
Received: by 10.28.1.2 with SMTP id q5\r
From: Netflix <info@account.netflix.com>\r
Subject: Your Netflix receipt\r
Message-ID: <one@netflix.com>\r
Authentication-Results: mx.google.com; dmarc=pass header.from=netflix.com\r
Content-Type: text/plain\r
\r
Your monthly subscription renews automatically.\r
Total $17.99\r

"""

@Test func scanningReadsBillingMailWithoutTouchingAnythingElse() async throws {
    let personal = "From: Sam <sam@gmail.com>\r\nSubject: Re: that invoice\r\n\r\n"
    let head = "From: Netflix <info@account.netflix.com>\r\nSubject: Your Netflix receipt\r\n\r\n"
    let stream = ScriptedStream { command in
        func message(_ uid: Int, _ body: String) -> String {
            "* \(uid) FETCH (UID \(uid) INTERNALDATE \"17-May-2026 02:44:25 -0700\" BODY[] {\(body.utf8.count)}\r\n\(body))\r\n"
        }
        if command.hasPrefix("LIST") { return "* LIST (\\HasNoChildren) \"/\" \"INBOX\"\r\n* LIST (\\All \\HasNoChildren) \"/\" \"[Gmail]/All Mail\"\r\n" }
        if command.hasPrefix("UID SEARCH") { return "* SEARCH 4 9\r\n" }
        if command.contains("HEADER.FIELDS") { return message(9, personal) + message(4, head) }
        if command.hasPrefix("UID FETCH") { return message(4, receipt) }
        return ""
    }
    let result = try await MailScanner(provider: .gmail, address: "me@example.com", password: "abcd efgh") { stream }.scan(since: Day(2026, 1, 1))

    #expect(result.events.map(\.merchant) == ["Netflix"])
    #expect(result.events.first?.amount == Decimal(string: "17.99"))
    #expect(result.events.first?.isSenderVerified == true)
    #expect(stream.commands.contains("LOGIN \"me@example.com\" \"abcdefgh\""))
    // Only the receipt was opened, and nothing could have been changed.
    #expect(stream.commands.filter { $0.hasPrefix("UID FETCH") && $0.contains("HEADER") == false }.allSatisfy { $0.hasPrefix("UID FETCH 4 ") })
    #expect(stream.commands.contains { $0.hasPrefix("SELECT") || $0.hasPrefix("UID STORE") || $0.contains("BODY[") } == false)
}

@Test func aPasswordCannotSmuggleInACommand() {
    #expect(throws: MailFailure.signInRefused) { try IMAPSession.quoted("x\"\r\nT9 DELETE INBOX") }
    #expect((try? IMAPSession.quoted("a\"b\\c")) == "\"a\\\"b\\\\c\"")
}

/// An email the search never asks for is one the parser never sees.
@Test func theSearchCoversEverySubjectTheParserKnows() {
    for phrase in BillingEmailParser.subjectRules.flatMap(\.1) {
        // Phrases may stop mid-word, as in "has been cancel".
        let words = phrase.split { $0.isLetter == false }.map(String.init)
        let isCovered = MailScanner.subjectWords.contains { word in words.contains(word) || word.hasPrefix(words.last ?? word) }
        #expect(isCovered, "\(phrase)")
    }
}
