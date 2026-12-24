import Foundation
@testable import TallyCore

/// Every fixture in this folder is invented. Never paste real statements here.
let today = Day(2026, 6, 15)

func charge(_ day: Day, _ amount: String, _ descriptor: String, account: String = "card") -> Charge {
    Charge(
        id: "\(descriptor)-\(day.number)-\(amount)", day: day, amount: Decimal(string: amount) ?? 0,
        descriptor: descriptor, account: account
    )
}

/// `count` monthly charges, the last one `ending`.
func monthly(_ count: Int, ending: Day, _ amount: String, _ descriptor: String) -> [Charge] {
    (0..<count).reversed().map { charge(ending.adding(months: -$0), amount, descriptor) }
}

/// Keeps the account's history running up to today, as a real one would.
let everyday = (0..<24).map { charge(today.adding(days: -$0 * 4), "\(6 + ($0 * 7) % 31).\(10 + $0)", "SQ *CORNER BAKERY") }

func detect(_ charges: [Charge], emails: [BillingEvent] = []) -> DetectionResult {
    Detector().detect(charges: charges + everyday, emails: emails, today: today)
}

func email(from address: String, name: String = "", _ subject: String, on day: Day, _ lines: [String]) -> MIMEMessage {
    MIMEMessage(messageID: "\(subject)-\(day.number)", senderName: name, senderAddress: address, subject: subject, date: day.date(), lines: lines, isAuthenticated: true)
}

func events(_ messages: MIMEMessage...) -> [BillingEvent] {
    messages.flatMap { BillingEmailParser().events(in: $0) }
}
