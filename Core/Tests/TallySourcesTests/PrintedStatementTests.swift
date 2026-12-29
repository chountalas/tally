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
    Printed(name: "sections without signs, and money that went back", lines: [
        "December 16, 2025 to January 15, 2026", "Deposits", "01/02/26 PAYROLL ACME 2,000.00", "Total deposits $2,000.00",
        "Withdrawals", "12/28/25 NETFLIX.COM 15.49", "Security deposit", "01/03/26 SPOTIFY USA 11.99", "Total withdrawals $27.48"
    ]),
    Printed(name: "sections with a minus for money out", lines: [
        "for December 16, 2025 to January 15, 2026", "Beginning balance on December 16, 2025 $900.00", "Ending balance on January 15, 2026 $2,872.52", "Deposits and other additions", "Date Description Amount",
        "01/02/26 PAYROLL ACME 2,000.00", "Withdrawals and other subtractions", "12/28/25 NETFLIX.COM -15.49", "01/03/26 SPOTIFY USA -11.99"
    ]),
    Printed(name: "the balance once a day", lines: [
        "Statement period 16 Dec 2025 to 15 Jan 2026", "Date Description Credits Debits Balance", "Beginning balance 900.00",
        "12/28 NETFLIX.COM 15.49 884.51", "1/2 PAYROLL ACME 2,000.00", "1/3 SPOTIFY USA 11.99 2,872.52"
    ]),
    Printed(name: "newest first", lines: [
        "Closing balance 2,872.52", "03/01/2026 SPOTIFY USA 11.99 2,872.52", "02/01/2026 PAYROLL ACME 2,000.00 2,884.51", "28/12/2025 NETFLIX.COM 15.49 884.51", "Opening balance 900.00"
    ]),
    Printed(name: "dates with dots", lines: [
        "Opening balance 900,00", "28.12.2025 NETFLIX.COM 15,49 884,51", "02.01.2026 PAYROLL ACME 2.000,00 2.884,51", "03.01.2026 SPOTIFY USA 11,99 2.872,52"
    ]),
    Printed(name: "a card that names its purchases transactions", lines: [
        "Minimum Payment Due $35.00", "Credit Limit $5,000.00", "Payments, Credits and Adjustments", "Jan 2 ONLINE PYMT - $2,000.00", "SAM SMITH #1234: Transactions", "Dec 28, 2025 NETFLIX.COM $15.49", "Jan 3, 2026 SPOTIFY USA $11.99"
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

/// The charges and money in, and how many lines were given up on.
private func read(_ lines: [String]) throws -> (charges: [Charge], unreadable: Int) {
    let printed = PrintedStatement(lines: lines, today: Day(2026, 6, 1))
    return (printed.charges == 0 ? [] : try StatementReader.read(rows: printed.rows).charges.sorted { $0.day < $1.day }, printed.unreadable)
}

@Test(arguments: statements.indices) func readsEveryPrintedLayoutTheSameWay(index: Int) throws {
    let (charges, unreadable) = try read(statements[index].lines)
    let name = Comment(rawValue: statements[index].name)
    #expect(unreadable == 0, name)
    #expect(charges.map(\.day) == [Day(2025, 12, 28), Day(2026, 1, 2), Day(2026, 1, 3)], name)
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), -2000, Decimal(string: "11.99")], name)
    #expect(charges.first?.descriptor.hasPrefix("NETFLIX.COM") == true, name)
}

/// What the statement doesn't settle has to be said, never guessed.
@Test(arguments: [
    // No balance to start from, so nothing says which way the first one went.
    (["Date Description Amount Balance", "12/28/2025 PAYROLL ACME 2,000.00 2,884.51", "01/03/2026 SPOTIFY USA 11.99 2,872.52"], ["11.99"], 1),
    // Money out and money in are columns, and a line of text doesn't keep those.
    (["Date Description Debits Credits", "12/28/2025 NETFLIX.COM 15.49", "01/02/2026 PAYROLL ACME 2,000.00"], [], 2),
    // The balance doesn't fit the amount.
    (["Beginning balance 900.00", "12/28/2025 NETFLIX.COM 15.49 884.51", "01/02/2026 HULU 7.99 800.00", "01/03/2026 SPOTIFY USA 11.99 788.01"], ["15.49", "11.99"], 1),
    // 1 234,56, or 234,56 paid to someone whose name ends in 1.
    (["Statement date 15/01/2026", "Withdrawals", "28/12/2025 LOYER DUPONT 1 234,56", "28/12/2025 NETFLIX.COM 15,49"], ["15.49"], 1),
    // Nothing says what the second amount is.
    (["Statement date January 15, 2026", "Withdrawals", "12/28 NETFLIX.COM 15.49 21.30"], [], 1)
]) func whatIsNotSettledIsCounted(lines: [String], amounts: [String], unreadable: Int) throws {
    let found = try read(lines)
    #expect(found.charges.map(\.amount) == amounts.map { Decimal(string: $0) })
    #expect(found.unreadable == unreadable)
}

/// Amounts that belong to nobody: totals, what is due, what was left each day.
@Test(arguments: [
    ["Beginning balance 900.00", "12/28/2025 NETFLIX.COM 15.49 884.51", "Total withdrawals 15.49 884.51", "Totals $2,000.00 $15.49"],
    ["Statement date January 15, 2026", "Withdrawals", "12/28 NETFLIX.COM 15.49", "Jan 15, 2026 Minimum payment due $35.00", "Jan 15 Total new charges 15.49", "Daily ending balance", "Dec 28 884.51 Jan 2 2,884.51"],
    ["Statement date January 15, 2026", "Purchases", "12/28 NETFLIX.COM 15.49", "EXCHANGE RATE 1.29"]
]) func onlyTheChargeIsCounted(lines: [String]) throws {
    let found = try read(lines)
    #expect(found.charges.map(\.amount) == [Decimal(string: "15.49")])
    #expect(found.unreadable == 0)
}

@Test func aCurrencyPrintedByTheAmountIsKept() throws {
    let found = try read(["Statement date January 15, 2026", "Purchases", "12/28 NETFLIX.COM CAD 15.49", "01/03 SPOTIFY USA USD 11.99"])
    #expect(found.charges.map(\.currency) == ["CAD", "USD"])
    // What it cost there, and then what was charged here.
    let abroad = try read(["Statement date January 15, 2026", "Withdrawals", "12/28 NETFLIX.COM GBP 11.99 15.49", "01/03 SPOTIFY USA 11.99"])
    #expect(abroad.charges.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99")])
}

/// Searching one for amounts over and over once took minutes.
@Test(.timeLimit(.minutes(1))) func aLineOfNothingButAmountsIsPassedOver() throws {
    let amounts = String(repeating: " 1.11", count: 20_000)
    #expect(PrintedStatement(lines: Array(repeating: "12/28/2025 NETFLIX.COM" + amounts, count: 50), today: Day(2026, 6, 1)).charges == 0)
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
    draw("Purchases", x: 40, y: 720)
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
