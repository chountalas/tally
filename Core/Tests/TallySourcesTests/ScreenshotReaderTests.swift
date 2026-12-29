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
