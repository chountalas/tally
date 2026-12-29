import CoreGraphics
import Foundation
import Testing
import TallyCore
@testable import TallySources

/// Words found in a picture, written as "x y text" with y counted down from the top.
private func rows(_ words: String) -> [[PageText.Piece]] {
    PageText.rows(words.split(separator: "\n").map { line in
        let parts = line.split(separator: " ", maxSplits: 2)
        return PageText.Piece(text: String(parts[2]), box: CGRect(x: Double(parts[0]) ?? 0, y: 2000 - (Double(parts[1]) ?? 0), width: 200, height: 20))
    })
}

@Test func readsTheiPhonesOwnListOfSubscriptions() {
    let found = ScreenshotReader.subscriptions(in: rows("""
    180 40 Subscriptions
    40 135 Active
    50 174 max
    120 160 HBO Max
    120 188 Ad-Free (Yearly)
    120 216 Renews January 12
    120 300 Tiny Garden Journal
    400 300 $2.99
    120 328 Plus (1 Month)
    120 356 Renews Dec 30, 2026
    120 440 Headspace
    120 468 Expires January 3
    40 540 Inactive
    120 600 Hulu
    120 628 Expired March 4, 2024
    """), today: Day(2026, 12, 28))
    #expect(found.map(\.name) == ["HBO Max", "Tiny Garden Journal"])
    #expect(found.map(\.cadence) == [.annual, .monthly])
    #expect(found.map(\.nextDay) == [Day(2027, 1, 12), Day(2026, 12, 30)])
    #expect(found.map(\.amount) == [nil, Decimal(string: "2.99")])
}

@Test func otherwiseItLooksForServicesWithAPrice() {
    let found = ScreenshotReader.subscriptions(in: rows("""
    40 100 December 28
    40 140 NETFLIX.COM
    400 140 -$15.49
    40 180 Corner Bakery
    400 180 -$8.20
    40 220 SPOTIFY USA
    400 220 -$11.99
    """), today: Day(2026, 12, 28))
    #expect(found.map(\.name) == ["Netflix", "Spotify"])
    #expect(found.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99")])
}

/// A cancelled subscription must not come back as one the person pays for.
@Test(arguments: ["Expires January 3", "Expired March 4, 2024", "Subscription ends on Jan 14, 2027", "Canceled", "Läuft am 3. Januar ab"])
func nothingComesBackFromAListOfCancelledOnes(status: String) {
    #expect(ScreenshotReader.subscriptions(in: rows("120 160 Netflix\n400 160 $15.49\n120 188 Standard (Monthly)\n120 216 \(status)"), today: Day(2026, 12, 28)).isEmpty)
}

/// Each would be a plausible wrong price, period or date.
@Test(arguments: [
    ("$1,299.00", "Gold (Yearly)", "Renews January 12", "1299", Cadence.annual, Day(2027, 1, 12)),
    ("1.299,00 €", "Gold (Yearly)", "Renews on 01/12/2027", "1299", .annual, Day(2027, 1, 12)),
    ("$22.99", "Annual plan, billed monthly", "Renews December 20", "22.99", .monthly, Day(2027, 1, 20)),
    ("Edit", "Standard", "Renews on 01.12.2027", nil, nil, Day(2027, 1, 12))
])
func readsPriceAndDateApart(price: String, plan: String, status: String, amount: String?, cadence: Cadence?, day: Day) throws {
    let found = ScreenshotReader.subscriptions(in: rows("120 160 The Week Magazine\n400 160 \(price)\n120 188 \(plan)\n120 216 \(status)"), today: Day(2026, 12, 28))
    let seen = try #require(found.first)
    #expect((seen.amount, seen.cadence, seen.nextDay) == (amount.flatMap { Decimal(string: $0) }, cadence, day))
}

@Test func chargesHaveDatesRefundsAndOtherCurrencies() {
    let found = ScreenshotReader.subscriptions(in: rows("40 100 28.12.2026 NETFLIX.COM -15,49\n40 140 SPOTIFY USA +$11.99\n40 180 AMAZON PRIME 139,00 €"), today: Day(2026, 12, 28))
    #expect(found.map(\.name) == ["Netflix", "Amazon Prime"])
    #expect(found.map(\.amount) == [Decimal(string: "15.49"), 139])
    #expect(found.map(\.currency) == [nil, "EUR"])
    #expect(found.map(\.cadence) == [nil, nil])
}

@Test func overlappingPicturesGiveEachOneOnce() {
    let seen = { (words: String) in ScreenshotReader.subscriptions(in: rows(words), today: Day(2026, 12, 28)) }
    let all = "120 160 Patreon\n400 160 $5.00\n120 188 Ana (Monthly)\n120 216 Renews January 20\n120 300 Patreon\n400 300 $12.00\n120 328 Ben (Monthly)\n120 356 Renews January 22"
    // The name of the first one has scrolled away.
    let cut = "120 188 Premium (Monthly)\n120 216 Renews January 20\n120 300 Patreon\n120 328 Ben (Monthly)\n120 356 Renews January 22"
    #expect(SeenSubscription.joined(seen(cut) + seen(all)).map(\.amount) == [12, 5])
}
