import Foundation
import TallyCore

public extension Library {
    /// An invented year of spending for looking around before connecting
    /// anything. It goes through the same detection as real data.
    static func sample(today: Day = .today()) -> Library {
        var library = Library()
        var bank = Source(kind: .bank, name: "Sample Bank", added: today)
        bank.accounts = ["Everyday card"]
        bank.lastChecked = today.date()
        var mail = Source(kind: .mail(host: "mail.example.com", address: "you@example.com"), name: "you@example.com", added: today)
        mail.lastChecked = today.date()
        library.add(bank)
        library.add(mail)
        library.record(charges: sampleCharges(today), from: bank.id, today: today)
        library.record(mail: sampleMail(today), from: mail.id, today: today)
        return library
    }

    private static func sampleCharges(_ today: Day) -> [Charge] {
        var charges: [Charge] = []
        func add(_ day: Day, _ cents: Int, _ line: String) {
            charges.append(Charge(id: "sample-\(charges.count)", day: day, amount: Decimal(cents) / 100, descriptor: line, account: "everyday"))
        }
        func monthly(_ daysAgo: Int, _ count: Int, _ line: String, _ cents: (Int) -> Int) {
            let last = today.adding(days: -daysAgo)
            for back in 0..<count { add(last.adding(months: -back, anchor: last.components.day), cents(back), line) }
        }
        monthly(27, 13, "NETFLIX.COM 866-579-7172 CA") { $0 < 1 ? 1999 : 1799 }
        monthly(21, 13, "SPOTIFY USA 877-7781161 NY") { $0 < 7 ? 1299 : 1199 }
        monthly(9, 10, "OPENAI *CHATGPT SUBSCR") { _ in 2000 }
        monthly(24, 12, "APPLE.COM/BILL 866-712-7753 CA") { _ in 999 }
        monthly(12, 13, "NYTIMES*NYTIMES DISC 800-698-4637 NY") { $0 < 6 ? 2500 : 1700 }
        monthly(18, 6, "ADOBE *CREATIVE CLOUD 408-536-6000 CA") { _ in 5999 }
        monthly(3, 13, "COMCAST CABLE COMM") { _ in 7999 }
        monthly(15, 13, "PACIFIC GAS ELECTRIC WEB ONLINE") { 6200 + ($0 * 1370) % 5400 }
        monthly(6, 8, "HARLOW AND FINCH") { _ in 4200 }
        monthly(150, 7, "HULU 877-8244858 CA") { _ in 1899 }
        add(today.adding(months: -12).adding(days: 11), 3599, "1PASSWORD TORONTO ON")
        add(today.adding(months: -24).adding(days: 11), 3599, "1PASSWORD TORONTO ON")
        add(today.adding(months: -7), 13900, "AMAZON PRIME*2K4LL0QJ3 AMZN.COM/BILL WA")
        for week in 0..<56 {
            add(today.adding(days: -week * 7 - 2), 4200 + (week * 1733) % 9100, "WHOLE FOODS MKT 10234")
            add(today.adding(days: -week * 7 - 5), 480 + (week * 131) % 700, "SQ *CORNER BAKERY")
        }
        return charges
    }

    private static func sampleMail(_ today: Day) -> [BillingEvent] {
        let apple = today.adding(days: -24)
        let messages = [
            message("no_reply@email.apple.com", "Your receipt from Apple.", apple, [
                "Receipt", "iCloud+", "iCloud+ with 2 TB (Monthly)", "Renews \(apple.adding(months: 1).long)", "$9.99"
            ]),
            message("hello@headspace.com", "Your free trial has started", today.adding(days: -9), [
                "Your free trial ends \(today.adding(days: 5).long).", "After that your annual subscription renews at $69.99 per year."
            ]),
            message("info@account.netflix.com", "Price update for your membership", today.adding(days: -50), [
                "Your monthly plan price is changing from $17.99 to $19.99 per month."
            ])
        ]
        return messages.flatMap { BillingEmailParser().events(in: $0) }
    }

    private static func message(_ from: String, _ subject: String, _ day: Day, _ lines: [String]) -> MIMEMessage {
        MIMEMessage(
            messageID: "sample-\(subject)-\(day.number)", senderName: "", senderAddress: from, subject: subject, date: day.date(), lines: lines, isAuthenticated: true
        )
    }
}

private extension Day {
    /// "June 4, 2026", the way receipts write it.
    var long: String {
        date().formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).month(.wide).day().year())
    }
}
