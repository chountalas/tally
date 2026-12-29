import Foundation
import TallyCore

/// Finds billing emails in the copies Apple Mail keeps on a Mac. That covers
/// every account set up there, without a password for any of them. Files are
/// only ever read.
public struct AppleMail: Sendable {
    public enum Failure: LocalizedError, Equatable {
        case notMail, empty, noAccess

        public var errorDescription: String? {
            switch self {
            case .notMail: "That isn’t the folder Apple Mail uses. Pick the one called Mail, inside Library."
            case .empty: "Apple Mail has no emails on this Mac yet. Add your account in Mail, let it load, then try again."
            case .noAccess: "Tally can’t read Apple Mail’s folder any more. Pick it again."
            }
        }
    }

    public struct Result: Sendable, Equatable {
        public var events: [BillingEvent] = []
        /// When Mail last wrote anything. Long ago means it hasn't been open.
        public var lastActive: Date?
        /// Whether Mail's notes about the accounts could be read. Without them nobody
        /// can vouch for a sender, which then says nothing about the emails.
        public var knowsAccounts = true
    }

    private struct File: Sendable {
        let url: URL
        let modified: Date
    }

    private struct Account: Sendable {
        let files: [File]
        /// The server whose checks on senders can be believed here, if any.
        let trustedServer: String?
        let isKnown: Bool
    }

    private let folder: URL

    /// `folder` is `~/Library/Mail`.
    public init(folder: URL) {
        self.folder = folder
    }

    /// Makes sure this is Mail's folder and that it can be read, before it is saved.
    public func check() throws {
        guard try accountFolders().isEmpty == false else { throw Failure.empty }
    }

    /// `savedAfter` skips what an earlier scan has seen. It goes by when Mail saved an
    /// email, not by when it was sent: Mail may only be opened weeks later.
    @concurrent
    public func scan(since start: Day, savedAfter: Date = .distantPast, progress: @escaping @Sendable (MailScanner.Progress) -> Void = { _ in }) async throws -> Result {
        var result = Result()
        let accounts = try await Self.inParallel(accountFolders(), every: 1) { folder in
            let server = Self.notes(folder.appending(path: ".mboxCache.plist"))
            let signatures = Self.notes(folder.deletingLastPathComponent().appending(path: "MailData/Signatures/AccountsMap.plist"))
            let files = try Self.messages(in: folder, except: Set(Self.ignoredFolders(among: server?["mboxes"], in: folder.path)))
            let link = (signatures?[folder.lastPathComponent] as? [String: Any])?["AccountURL"] as? String
            return Account(files: files, trustedServer: Self.trustedServer(at: link, serverCan: server?["capabilities"] as? [String] ?? []), isKnown: server != nil && signatures != nil)
        }
        result.knowsAccounts = accounts.allSatisfy(\.isKnown)
        result.lastActive = accounts.flatMap(\.files).map(\.modified).max()

        // Mail saves an email when it arrives or later, never before.
        let earliest = max(start.date(), savedAfter)
        let recent = accounts.flatMap { account in account.files.filter { $0.modified >= earliest }.map { ($0.url, account.trustedServer) } }
        let billing = try await Self.inParallel(recent, every: 400) { url, server in Self.isBilling(url) ? (url, server) : nil }

        let counter = Counter()
        progress(MailScanner.Progress(read: 0, total: billing.count))
        result.events = try await Self.inParallel(billing, every: 40) { url, server in
            Self.events(in: url, since: start, trustedServer: server)
        } afterEach: { count in
            progress(MailScanner.Progress(read: counter.add(count), total: billing.count))
        }.flatMap(\.self)
        return result
    }

    // MARK: Folders

    /// One folder per account, in the newest of the `V10`-like folders. Mail
    /// leaves the older ones behind when it moves to a new layout.
    private func accountFolders() throws -> [URL] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { throw Failure.noAccess }
        guard let newest = names.compactMap({ $0.wholeMatch(of: /V(\d+)/).flatMap { Int($0.1) } }).max() else {
            throw folder.lastPathComponent == "Mail" ? Failure.empty : Failure.notMail
        }
        let version = folder.appending(path: "V\(newest)", directoryHint: .isDirectory)
        guard let accounts = try? FileManager.default.contentsOfDirectory(at: version, includingPropertiesForKeys: nil) else { throw Failure.noAccess }
        return accounts.filter { UUID(uuidString: $0.lastPathComponent) != nil }
    }

    /// What the person sent, wrote or threw away says nothing about a subscription.
    static let ignoredMailboxes: Set<String> = [
        "junk", "junk mail", "junk e-mail", "junk email", "spam", "bulk", "bulk mail", "trash", "bin", "deleted messages", "deleted items", "drafts", "draft", "outbox", "sendlater",
        "sent", "sent mail", "sent messages", "sent items"
    ]

    /// The same mailboxes in any language. Mail notes what each one is for when the server says so.
    private static func ignoredFolders(among mailboxes: Any?, in path: String) -> [String] {
        let drafts = 1 << 12, junk = 1 << 14, sent = 1 << 15, trash = 1 << 16
        return (mailboxes as? [String: [String: Any]] ?? [:]).flatMap { name, notes in
            let folder = "\(path)/\(name).mbox"
            let isIgnored = (notes["IMAPMailboxAttributes"] as? Int ?? 0) & (drafts | junk | sent | trash) != 0
            return isIgnored ? [folder] : ignoredFolders(among: notes["IMAPMailboxChildren"], in: folder)
        }
    }

    /// Empty when Mail keeps no such file, `nil` when it is there and can't be read.
    private static func notes(_ url: URL) -> [String: Any]? {
        do {
            return try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        } catch {
            return nil
        }
    }

    /// Walks with `fts`, since there can be hundreds of thousands of files and
    /// `FileManager` takes many times as long over them.
    private static func messages(in account: URL, except ignored: Set<String>) throws -> [File] {
        guard let path = strdup(account.path) else { throw Failure.noAccess }
        defer { free(path) }
        var roots: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let walk = fts_open(&roots, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { throw Failure.noAccess }
        defer { fts_close(walk) }
        var files: [File] = []
        while let entry = fts_read(walk) {
            let url = URL(filePath: String(cString: entry.pointee.fts_path), directoryHint: .notDirectory)
            switch Int32(entry.pointee.fts_info) {
            case FTS_D:
                let name = url.lastPathComponent.lowercased()
                if name == "attachments" || ignored.contains(url.path) || name.hasSuffix(".mbox") && ignoredMailboxes.contains(String(name.dropLast(5))) { fts_set(walk, entry, FTS_SKIP) }
            case FTS_F where url.pathExtension == "emlx":
                files.append(File(url: url, modified: Date(timeIntervalSince1970: Double(entry.pointee.fts_statp.pointee.st_mtimespec.tv_sec))))
            // Going on without this account would skip its emails for good, since the next check starts from this one.
            // Mail may delete a mailbox meanwhile, and that one is only gone.
            case FTS_DNR, FTS_ERR, FTS_NS:
                if entry.pointee.fts_level == 0 || entry.pointee.fts_errno != ENOENT { throw Failure.noAccess }
            default: break
            }
        }
        return files
    }

    /// Whose checks on senders to believe in an account. Never settled by the emails
    /// in it, since whoever sends one can write anything there. Mail notes what an
    /// account's server can do, and only Gmail's has its own extensions. A folder
    /// named "[Gmail]" proves nothing: it comes along when someone moves away. For
    /// the others, Mail notes the address of each account it has a signature for.
    /// The rest can still raise questions.
    private static func trustedServer(at link: String?, serverCan features: [String]) -> String? {
        if features.contains("X-GM-EXT-1") { return MailProvider.gmail.trustedServer }
        // "imap://sam%40icloud.com/", sometimes with a server after another @.
        guard let link, let start = link.firstRange(of: "://")?.upperBound else { return nil }
        let parts = link[start...].prefix { $0 != "/" }.split(separator: "@")
        guard let login = parts.first?.removingPercentEncoding else { return nil }
        let provider = if let server = parts.dropFirst().last?.split(separator: ":").first {
            // An address can be the login of a server that isn't its own, so a server that is
            // named decides. iCloud has numbered ones, like "p61-imap.mail.me.com".
            MailProvider.all.first { server == $0.host || server.hasSuffix("-\($0.host)") }
        } else {
            MailProvider.matching(login)
        }
        // A Gmail address at another server is only the name of some other account.
        return provider == .gmail ? nil : provider?.trustedServer
    }

    // MARK: Messages

    private static let headerBytes = 48_000
    private static let trailerBytes = 64_000

    /// An `.emlx` file is a line with the size of the email, the email itself,
    /// and a property list with what Mail knows about it.
    private static func read(_ url: URL, upTo most: Int, withDate: Bool = false) -> (message: Data, received: Date?)? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: most), let lineEnd = data.prefix(32).firstIndex(of: UInt8(ascii: "\n")),
              let size = Int(String(decoding: data[..<lineEnd], as: UTF8.self).trimmingCharacters(in: .whitespaces)), (0...Int(Int32.max)).contains(size) else { return nil }
        let start = lineEnd + 1
        let message = Data(data[start...].prefix(size))
        guard withDate, (try? file.seek(toOffset: UInt64(start + size))) != nil, let trailer = try? file.read(upToCount: trailerBytes),
              let list = try? PropertyListSerialization.propertyList(from: trailer, format: nil) as? [String: Any],
              let seconds = (list["date-received"] as? NSNumber)?.doubleValue, seconds > 0 else { return (message, nil) }
        return (message, Date(timeIntervalSince1970: seconds))
    }

    private static func isBilling(_ url: URL) -> Bool {
        guard let message = read(url, upTo: headerBytes)?.message, let email = MIMEMessage(data: headers(["from", "subject"], in: message)) else { return false }
        return MailScanner.isWanted(subject: email.subject, sender: email.senderAddress)
    }

    private static func events(in url: URL, since start: Day, trustedServer: String?) -> [BillingEvent] {
        guard let (data, received) = read(url, upTo: MailScanner.mostBytes, withDate: true) else { return [] }
        // Gmail keeps what was sent in with the rest. Only what came in was checked.
        if trustedServer == MailProvider.gmail.trustedServer, MIMEMessage.isChecked(data) == false { return [] }
        guard let email = MIMEMessage(data: data, receivedAt: received, trustedServer: trustedServer), let date = email.date, Day(date) >= start else { return [] }
        return BillingEmailParser().events(in: email)
    }

    /// Only these headers, folded lines included. Tens of thousands of emails are
    /// looked at this way, and reading all of their headers takes far longer.
    static func headers(_ names: [String], in message: Data) -> Data {
        message.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var result = Data()
            var isWanted = false
            var start = 0
            while start < bytes.count, bytes[start] != UInt8(ascii: "\n"), bytes[start] != UInt8(ascii: "\r") {
                let line = bytes[start...].prefix { $0 != UInt8(ascii: "\n") }
                if line.first != UInt8(ascii: " "), line.first != UInt8(ascii: "\t") {
                    isWanted = names.contains { name in
                        // Setting this bit makes a letter lower case.
                        line.count > name.utf8.count && line[start + name.utf8.count] == UInt8(ascii: ":") && zip(name.utf8, line).allSatisfy { $0 == $1 | 0x20 }
                    }
                }
                if isWanted { result += Data(line) + [UInt8(ascii: "\n")] }
                start = line.endIndex + 1
            }
            return result
        }
    }

    // MARK: Many at once

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        func add(_ more: Int) -> Int {
            lock.withLock {
                count += more
                return count
            }
        }
    }

    /// A few batches at a time, so the rest of the Mac stays quick.
    private static func inParallel<Item: Sendable, Output: Sendable>(
        _ items: [Item], every size: Int, _ work: @escaping @Sendable (Item) throws -> Output?, afterEach: @escaping @Sendable (Int) -> Void = { _ in }
    ) async throws -> [Output] {
        var batches = items.split(every: size).makeIterator()
        return try await withThrowingTaskGroup(of: [Output].self) { group in
            func addNext() {
                guard let batch = batches.next() else { return }
                group.addTask {
                    try Task.checkCancellation()
                    let found = try batch.compactMap(work)
                    afterEach(batch.count)
                    return found
                }
            }
            for _ in 0..<4 { addNext() }
            var result: [Output] = []
            for try await found in group {
                result += found
                addNext()
            }
            return result
        }
    }
}
