import Foundation
import Network

/// Bytes to and from a mail server.
protocol ByteStream: Sendable {
    func send(_ data: Data) async throws
    func receive() async throws -> Data
    func close()
}

public enum MailFailure: LocalizedError, Equatable {
    case signInRefused, unreachable, serverSaid(String), unexpectedReply

    public var errorDescription: String? {
        switch self {
        case .signInRefused: "The mail server didn’t accept that address and app password."
        case .unreachable: "Tally couldn’t reach the mail server. Check your connection and try again."
        case .serverSaid(let text): "The mail server said: \(text)"
        case .unexpectedReply: "The mail server sent something Tally couldn’t read."
        }
    }
}

/// The small, read-only part of IMAP that Tally needs. It opens mailboxes with
/// EXAMINE and reads with PEEK, so it can't change, mark or delete any mail.
actor IMAPSession {
    /// One server reply: its text, plus any raw blocks sent inside it.
    struct Reply {
        var text = ""
        var literals: [Data] = []
    }

    struct Message {
        let uid: Int
        let receivedAt: Date?
        let data: Data
    }

    private static let longestLine = 4 << 20
    private static let largestLiteral = 8 << 20
    /// The most one command may send back in all.
    private static let largestAnswer = 64 << 20

    private let stream: any ByteStream
    private var buffer = Data()
    private var tagNumber = 0
    private var answered = 0
    private(set) var capabilities: Set<String> = []

    init(stream: any ByteStream) {
        self.stream = stream
    }

    nonisolated func close() {
        stream.close()
    }

    // MARK: Commands

    func open() async throws {
        let greeting = try await readReply()
        guard greeting.text.hasPrefix("* OK") else { throw MailFailure.unexpectedReply }
        try await refreshCapabilities()
    }

    func signIn(user: String, password: String) async throws {
        do {
            if capabilities.contains("AUTH=PLAIN"), capabilities.contains("SASL-IR") {
                let token = Data("\0\(user)\0\(password)".utf8).base64EncodedString()
                _ = try await run("AUTHENTICATE PLAIN \(token)")
            } else {
                _ = try await run("LOGIN \(try Self.quoted(user)) \(try Self.quoted(password))")
            }
        } catch MailFailure.serverSaid {
            throw MailFailure.signInRefused
        }
        // Servers may offer more once signed in.
        try await refreshCapabilities()
    }

    /// Mailboxes as (raw name, attributes in lower case).
    func mailboxes() async throws -> [(name: String, attributes: String)] {
        try await run("LIST \"\" \"*\"").compactMap { reply in
            guard let match = reply.text.firstMatch(of: /^\* LIST \(([^)]*)\) (?:"(?:[^"\\]|\\.)*"|NIL) (.*)$/.ignoresCase()) else { return nil }
            var name = String(match.2)
            if let literal = reply.literals.first { name = String(decoding: literal, as: UTF8.self) }
            if name.hasPrefix("\""), name.hasSuffix("\""), name.count >= 2 { name = String(name.dropFirst().dropLast().replacing(#/\\(.)/#) { $0.1 }) }
            return (name, match.1.lowercased())
        }
    }

    func examine(_ mailbox: String) async throws {
        _ = try await run("EXAMINE \(try Self.quoted(mailbox))")
    }

    func search(_ criteria: String) async throws -> [Int] {
        try await run("UID SEARCH \(criteria)").flatMap { reply -> [Int] in
            guard reply.text.uppercased().hasPrefix("* SEARCH") else { return [] }
            return reply.text.split(separator: " ").compactMap { Int($0) }
        }
    }

    /// `section` is the part of each message to read, such as `[]<0.65536>`.
    func fetch(_ uids: [Int], section: String) async throws -> [Message] {
        guard uids.isEmpty == false else { return [] }
        let list = uids.map(String.init).joined(separator: ",")
        return try await run("UID FETCH \(list) (UID INTERNALDATE BODY.PEEK\(section))").compactMap { reply in
            guard reply.text.firstMatch(of: #/^\* \d+ FETCH\b/#.ignoresCase()) != nil,
                  let uid = reply.text.firstMatch(of: /\bUID (\d+)/.ignoresCase()).flatMap({ Int($0.1) }), let data = reply.literals.first else { return nil }
            let received = reply.text.firstMatch(of: /INTERNALDATE "([^"]+)"/.ignoresCase()).flatMap { Self.internalDate(String($0.1)) }
            return Message(uid: uid, receivedAt: received, data: data)
        }
    }

    func signOut() async {
        _ = try? await run("LOGOUT")
        stream.close()
    }

    private func refreshCapabilities() async throws {
        let replies = try await run("CAPABILITY")
        let words = replies.first { $0.text.uppercased().hasPrefix("* CAPABILITY") }?.text.uppercased().split(separator: " ").map(String.init)
        capabilities = Set(words ?? [])
    }

    // MARK: Protocol

    /// Sends one command and returns every untagged reply before its result.
    private func run(_ command: String) async throws -> [Reply] {
        tagNumber += 1
        answered = 0
        let tag = "T\(tagNumber)"
        try await stream.send(Data("\(tag) \(command)\r\n".utf8))
        var replies: [Reply] = []
        while true {
            let reply = try await readReply()
            if reply.text.hasPrefix("\(tag) ") {
                let result = reply.text.dropFirst(tag.count + 1)
                if result.uppercased().hasPrefix("OK") { return replies }
                throw MailFailure.serverSaid(SimpleFINClient.clean(String(result.replacing(/^(NO|BAD)\s*(\[[^\]]*\])?\s*/.ignoresCase(), with: ""))))
            }
            if reply.text.hasPrefix("+") {
                // The server wants more of a sign-in; an empty line ends it
                // with a normal failure.
                try await stream.send(Data("\r\n".utf8))
                continue
            }
            if reply.text.uppercased().hasPrefix("* BYE"), command != "LOGOUT" { throw MailFailure.unreachable }
            replies.append(reply)
        }
    }

    private func readReply() async throws -> Reply {
        var reply = Reply()
        while true {
            let line = String(decoding: try await readLine(), as: UTF8.self)
            guard let match = line.firstMatch(of: /\{(\d+)\}$/) else {
                reply.text += line
                return reply
            }
            guard let size = Int(match.1), size <= Self.largestLiteral else { throw MailFailure.unexpectedReply }
            reply.text += line[..<match.range.lowerBound]
            reply.literals.append(try await read(size))
        }
    }

    private func readLine() async throws -> Data {
        var searched = 0
        while true {
            if let end = buffer.dropFirst(searched).firstRange(of: Data("\r\n".utf8)) {
                let line = Data(buffer[buffer.startIndex..<end.lowerBound])
                buffer = Data(buffer[end.upperBound...])
                return line
            }
            guard buffer.count < Self.longestLine else { throw MailFailure.unexpectedReply }
            // The line break itself may be split between two reads.
            searched = max(0, buffer.count - 1)
            try await receiveMore()
        }
    }

    private func receiveMore() async throws {
        let data = try await stream.receive()
        answered += data.count
        guard answered <= Self.largestAnswer else { throw MailFailure.unexpectedReply }
        buffer.append(data)
    }

    private func read(_ count: Int) async throws -> Data {
        while buffer.count < count { try await receiveMore() }
        let data = Data(buffer.prefix(count))
        buffer = Data(buffer.dropFirst(count))
        return data
    }

    // MARK: Formats

    /// A line break inside a quoted value would start a second command.
    static func quoted(_ text: String) throws -> String {
        guard text.utf8.allSatisfy({ $0 >= 32 && $0 != 127 }) else { throw MailFailure.signInRefused }
        return "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }

    static func internalDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}

/// A TLS connection. The system checks the server's certificate.
final class NetworkStream: ByteStream {
    private let connection: NWConnection
    private let timeout: Duration

    init(host: String, port: UInt16 = 993, usesTLS: Bool = true, timeout: Duration = .seconds(45)) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 993, using: usesTLS ? .tls : .tcp)
        self.timeout = timeout
        // Offline, or no such server: say so now rather than wait it out.
        connection.stateUpdateHandler = { [connection] state in
            if case .waiting = state { connection.cancel() }
        }
        connection.start(queue: DispatchQueue(label: "app.tally.mail"))
    }

    func send(_ data: Data) async throws {
        try await perform { done in
            self.connection.send(content: data, completion: .contentProcessed { error in done(error == nil ? .success(Data()) : .failure(MailFailure.unreachable)) })
        }
    }

    func receive() async throws -> Data {
        try await perform { done in
            self.connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { data, _, _, _ in
                if let data, data.isEmpty == false { done(.success(data)) } else { done(.failure(MailFailure.unreachable)) }
            }
        }
    }

    func close() {
        connection.cancel()
    }

    /// Cancelling the connection makes a stuck read or write finish with an
    /// error, which covers both a silent server and a cancelled scan.
    @discardableResult
    private func perform(_ body: @escaping @Sendable (@escaping @Sendable (Result<Data, any Error>) -> Void) -> Void) async throws -> Data {
        let limit = Task { [connection, timeout] in
            try await Task.sleep(for: timeout)
            connection.cancel()
        }
        defer { limit.cancel() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in body { continuation.resume(with: $0) } }
        } onCancel: {
            connection.cancel()
        }
    }
}
