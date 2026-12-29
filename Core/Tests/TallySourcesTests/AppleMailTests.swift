import Foundation
import Testing
@testable import TallyCore
@testable import TallySources

/// A made-up `~/Library/Mail`, laid out the way Mail does it.
private struct MailFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "tally-\(UUID())/Mail")

    func add(_ name: String, to mailbox: String, of account: String, received: Day, saved: Day? = nil, headers: String = "", from: String = "Netflix <info@account.netflix.com>") throws {
        let folder = url.appending(path: "V10/\(account)/\(mailbox).mbox/\(account)/Data/1/Messages")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let email = "\(headers)From: \(from)\nSubject: Your Netflix\n receipt\nMessage-ID: <\(name)@netflix.com>\nContent-Type: text/plain\n\nYour monthly subscription renews automatically.\nTotal $17.99\n"
        let list = try PropertyListSerialization.data(fromPropertyList: ["date-received": Int(received.date().timeIntervalSince1970)], format: .xml, options: 0)
        let file = folder.appending(path: "\(name).emlx")
        try (Data("\(email.utf8.count)      \n\(email)".utf8) + list).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: (saved ?? received).date()], ofItemAtPath: file.path)
    }

    /// What Mail notes about an account's server.
    func note(_ features: [String], mailboxes: [String: Any] = [:], of account: String) throws {
        let folder = url.appending(path: "V10/\(account)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["capabilities": features, "mboxes": mailboxes], format: .binary, options: 0).write(to: folder.appending(path: ".mboxCache.plist"))
    }

    /// What Mail notes about the accounts that have a signature.
    func note(_ link: String, for account: String) throws {
        let folder = url.appending(path: "V10/MailData/Signatures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: [account: ["AccountURL": link]], format: .xml, options: 0).write(to: folder.appending(path: "AccountsMap.plist"))
    }

    func remove() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

private let gmail = "0B1F2A6C-0000-4000-8000-000000000001"
private let small = "0B1F2A6C-0000-4000-8000-000000000002"
private let passed = "Received: by 10.28.1.2 with SMTP id q5\nAuthentication-Results: mx.google.com; dmarc=pass header.from=netflix.com\n"

@Test func appleMailGivesTheBillingEmailsOfEveryAccount() async throws {
    let mail = MailFolder()
    defer { mail.remove() }
    let spam = ["IMAPMailboxAttributes": 16448], all = ["IMAPMailboxAttributes": 1088]
    try mail.note(["IDLE", "X-GM-EXT-1"], mailboxes: ["[Gmail]": ["IMAPMailboxAttributes": 34, "IMAPMailboxChildren": ["Correo no deseado": spam, "All Mail": all]]], of: gmail)
    try mail.note(["IDLE"], of: small)
    try mail.add("inbox", to: "[Gmail].mbox/All Mail", of: gmail, received: Day(2026, 5, 17), headers: passed)
    try mail.add("junk", to: "[Gmail].mbox/Spam", of: gmail, received: Day(2026, 5, 17), headers: passed)
    try mail.add("junk in Spanish", to: "[Gmail].mbox/Correo no deseado", of: gmail, received: Day(2026, 5, 17), headers: passed)
    try mail.add("mine", to: "[Gmail].mbox/All Mail", of: gmail, received: Day(2026, 5, 17), from: "me@example.com")
    try mail.add("old", to: "INBOX", of: gmail, received: Day(2024, 5, 17), saved: Day(2026, 5, 18), headers: passed)
    // Moved here from Gmail, folders and all. Only this email says Google checked it.
    try mail.add("forged", to: "[Gmail].mbox/All Mail", of: small, received: Day(2026, 5, 17), headers: passed)

    let result = try await AppleMail(folder: mail.url).scan(since: Day(2026, 1, 1))
    let events = Dictionary(uniqueKeysWithValues: result.events.map { ($0.id, $0) })
    #expect(Set(events.keys) == ["inbox@netflix.com", "forged@netflix.com"])
    #expect(events["inbox@netflix.com"]?.isSenderVerified == true)
    #expect(events["inbox@netflix.com"]?.amount == Decimal(string: "17.99"))
    #expect(events["inbox@netflix.com"]?.day == Day(2026, 5, 17))
    #expect(events["forged@netflix.com"]?.isSenderVerified == false)
}

@Test(arguments: [
    ("imap://sam%40icloud.com/", true), ("imap://sam%40me.com@imap.mail.me.com/", true), ("imap://sam@p61-imap.mail.me.com:993/", true),
    ("imap://sam%40example.com/", false), ("imap://sam%40icloud.com@mail.example.com/", false)
])
func theAddressOfAnAccountSaysWhoseChecksCount(link: String, isTrusted: Bool) async throws {
    let mail = MailFolder()
    defer { mail.remove() }
    try mail.note(link, for: small)
    try mail.add("inbox", to: "INBOX", of: small, received: Day(2026, 5, 17), headers: "Authentication-Results: dmarc.icloud.com; dmarc=pass header.from=netflix.com\n")

    let result = try await AppleMail(folder: mail.url).scan(since: Day(2026, 1, 1))
    #expect(result.events.map(\.isSenderVerified) == [isTrusted])
}

/// Nobody can vouch for a sender then, and that must not take back what an earlier check confirmed.
@Test func notesThatCannotBeReadAreNoticed() async throws {
    let mail = MailFolder()
    defer { mail.remove() }
    try mail.add("inbox", to: "INBOX", of: gmail, received: Day(2026, 5, 17), headers: passed)
    #expect(try await AppleMail(folder: mail.url).scan(since: Day(2026, 1, 1)).knowsAccounts)
    try Data("bplist00".utf8).write(to: mail.url.appending(path: "V10/\(gmail)/.mboxCache.plist"))
    let result = try await AppleMail(folder: mail.url).scan(since: Day(2026, 1, 1))
    #expect(result.knowsAccounts == false)
    #expect(result.events.map(\.isSenderVerified) == [false])
}

/// Mail may stay closed for weeks. What it loads then is weeks old and still new to Tally.
@Test func anEmailThatMailLoadsLateIsStillRead() async throws {
    let mail = MailFolder()
    defer { mail.remove() }
    try mail.add("seen", to: "INBOX", of: gmail, received: Day(2026, 5, 1), headers: passed)
    try mail.add("late", to: "INBOX", of: gmail, received: Day(2026, 5, 10), saved: Day(2026, 6, 20), headers: passed)

    let result = try await AppleMail(folder: mail.url).scan(since: Day(2026, 1, 1), savedAfter: Day(2026, 6, 15).date())
    #expect(result.events.map(\.id) == ["late@netflix.com"])
    #expect(result.lastActive.map { Day($0) } == Day(2026, 6, 20))
}

/// The next check starts from this one, so an account left out now would stay left out.
@Test(arguments: ["V10/\(small)", "V10/\(gmail)/Work.mbox"])
func aFolderThatCannotBeReadStopsTheCheck(path: String) async throws {
    let mail = MailFolder()
    defer { mail.remove() }
    try mail.add("inbox", to: "INBOX", of: gmail, received: Day(2026, 5, 17))
    let locked = mail.url.appending(path: path)
    try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0])
    await #expect(throws: AppleMail.Failure.noAccess) { try await AppleMail(folder: mail.url).scan(since: Day(2026, 1, 1)) }
}

@Test func onlyMailsOwnFolderIsAccepted() throws {
    let other = FileManager.default.temporaryDirectory.appending(path: "tally-\(UUID())")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: other) }
    #expect(throws: AppleMail.Failure.notMail) { try AppleMail(folder: other).check() }
    #expect(throws: AppleMail.Failure.noAccess) { try AppleMail(folder: other.appending(path: "gone")).check() }
}
