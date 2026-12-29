import CoreText
import Foundation
import Testing
import TallyCore
@testable import TallySources

private struct Printed {
    let name: String
    let lines: [String]
}

/// Netflix on Dec 28 2025, Spotify on Jan 3 2026 and money that came in, as different banks print them.
private let statements = [
    Printed(name: "card, no years, payments with a minus", lines: [
        "Opening/Closing Date 12/16/25 - 01/15/26", "PAYMENTS AND OTHER CREDITS", "01/02 Payment Thank You-Mobile -2,000.00",
        "PURCHASE", "12/28 NETFLIX.COM 866-579-7172 CA 15.49", "01/03 01/04 SPOTIFY USA 877-7781161 NY 11.99", "Total fees charged in 2026 $0.00"
    ]),
    Printed(name: "account with a running balance", lines: [
        "January 15, 2026", "Date Description Amount Balance", "12/20 Beginning Balance 900.00",
        "12/28 NETFLIX.COM -15.49 884.51", "01/02 PAYROLL ACME 2,000.00 2,884.51", "01/03 SPOTIFY USA -11.99 2,872.52"
    ]),
    Printed(name: "a plus for money in and a minus for money out", lines: [
        "Statement date January 15, 2026", "12/28 NETFLIX.COM -15.49", "01/02 PAYROLL ACME +2,000.00", "01/03 SPOTIFY USA -11.99"
    ]),
    Printed(name: "a plus for money in and nothing for money out", lines: [
        "Statement date January 15, 2026", "12/28 NETFLIX.COM 15.49", "01/02 PAYROLL ACME +2,000.00", "01/03 SPOTIFY USA 11.99"
    ]),
    Printed(name: "sections without signs", lines: [
        "December 16, 2025 to January 15, 2026", "Deposits and other additions", "01/02/26 PAYROLL ACME 2,000.00", "Total deposits $2,000.00",
        "Withdrawals and other subtractions", "12/28/25 NETFLIX.COM 15.49", "01/03/26 SPOTIFY USA 11.99"
    ]),
    Printed(name: "month names and CR", lines: [
        "Statement date Jan 15, 2026", "Dec 28 NETFLIX.COM $15.49", "Jan 2 PAYMENT RECEIVED $2,000.00 CR", "Jan 3 SPOTIFY USA $11.99"
    ]),
    Printed(name: "only the balance says which way it went", lines: [
        "Statement period 16 Dec 2025 to 15 Jan 2026", "Date Description Withdrawals Deposits Balance", "Opening balance 900.00",
        "28 Dec NETFLIX.COM 15.49 884.51", "02 Jan PAYROLL ACME 2,000.00 2,884.51", "03 Jan SPOTIFY USA 11.99 2,872.52"
    ]),
    Printed(name: "one date for a whole day", lines: [
        "Your statement: 16 December to 15 January, 2026", "Money in 2,000.00", "Date Description Money out Money in Balance", "Balance brought forward 900.00",
        "28 December NETFLIX.COM 15.49 884.51", "2 January PAYROLL ACME 2,000.00 2,884.51", "3 January SPOTIFY USA 11.99 2,872.52"
    ]),
    Printed(name: "cash back before the amount", lines: [
        "Dec 16 - Jan 15, 2026", "12/28/2025 NETFLIX.COM 1% $0.15 $15.49", "01/02/2026 ACH Deposit Internet transfer -$2,000.00", "01/03/2026 SPOTIFY USA 2% $0.24 $11.99"
    ])
]

@Test(arguments: statements.indices) func readsEveryPrintedLayoutTheSameWay(index: Int) throws {
    let rows = PrintedStatement.rows(in: statements[index].lines, today: Day(2026, 6, 1))
    let charges = try StatementReader.read(rows: rows).charges.sorted { $0.day < $1.day }
    let name = Comment(rawValue: statements[index].name)
    #expect(charges.map(\.day) == [Day(2025, 12, 28), Day(2026, 1, 2), Day(2026, 1, 3)], name)
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), -2000, Decimal(string: "11.99")], name)
    #expect(charges.first?.descriptor.hasPrefix("NETFLIX.COM") == true, name)
}

@Test func aChargeWithoutADateHappenedOnTheLastOne() throws {
    let rows = PrintedStatement.rows(in: ["Balance brought forward 100.00", "28 Dec 2025 NETFLIX.COM 15.49 84.51", "SPOTIFY USA 11.99 72.52", "REFUND ACME 5.00 77.52", "Total withdrawals 27.48 77.52"], today: Day(2026, 6, 1))
    let charges = try StatementReader.read(rows: rows).charges
    #expect(charges.map(\.day) == Array(repeating: Day(2025, 12, 28), count: 3))
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99"), -5])
}

@Test func aCurrencyPrintedByTheAmountIsKept() throws {
    let rows = PrintedStatement.rows(in: ["Statement date January 15, 2026", "12/28 NETFLIX.COM CAD 15.49", "01/03 SPOTIFY USA USD 11.99"], today: Day(2026, 6, 1))
    #expect(try StatementReader.read(rows: rows).charges.map(\.currency) == ["CAD", "USD"])
}

/// Columns are separate pieces of text in a real PDF, drawn in any order.
@Test func aPDFsColumnsBecomeLines() async throws {
    let data = NSMutableData()
    var page = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &page, nil) })
    func draw(_ text: String, x: CGFloat, y: CGFloat) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
    }
    context.beginPDFPage(nil)
    draw("Statement closing date 01/15/2026", x: 40, y: 740)
    for (row, amount) in ["15.49", "11.99"].enumerated() { draw(amount, x: 520, y: 700 - CGFloat(row) * 16) }
    for (row, name) in ["NETFLIX.COM", "SPOTIFY USA"].enumerated() { draw(name, x: 120, y: 700 - CGFloat(row) * 16) }
    for (row, day) in ["12/28", "01/03"].enumerated() { draw(day, x: 40, y: 700 - CGFloat(row) * 16) }
    context.endPDFPage()
    context.closePDF()

    let charges = try await StatementReader.readPDF(data as Data).charges
    #expect(charges.map(\.descriptor) == ["NETFLIX.COM", "SPOTIFY USA"])
    #expect(charges.map(\.day) == [Day(2025, 12, 28), Day(2026, 1, 3)])
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99")])
}
