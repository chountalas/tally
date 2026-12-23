import Foundation
@testable import TallyCore

/// Every fixture in this folder is invented. Never paste real statements here.
let today = Day(2026, 6, 15)

func email(from address: String, name: String = "", _ subject: String, on day: Day, _ lines: [String]) -> MIMEMessage {
    MIMEMessage(messageID: "\(subject)-\(day.number)", senderName: name, senderAddress: address, subject: subject, date: day.date(), lines: lines, isAuthenticated: true)
}

func events(_ messages: MIMEMessage...) -> [BillingEvent] {
    messages.flatMap { BillingEmailParser().events(in: $0) }
}
