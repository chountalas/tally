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
    ]),
    Printed(name: "the amount on the next line", lines: [
        "Statement from December 16, 2025 to January 15, 2026", "Opening Balance 900.00", "28 Dec Contactless purchase - 2039", "NETFLIX.COM 15.49 884.51",
        "2 Jan PAYROLL ACME 2,000.00 2,884.51", "3 Jan Online payment - 8812", "SPOTIFY USA 11.99 2,872.52"
    ]),
    Printed(name: "a card with what is owed after each line", lines: [
        "Statement date January 15, 2026", "Credit limit $5,000.00", "Minimum payment due $35.00", "Previous balance 2,500.00",
        "12/28 NETFLIX.COM 15.49 2,515.49", "01/02 PAYMENT -2,000.00 515.49", "01/03 SPOTIFY USA 11.99 527.48"
    ]),
    Printed(name: "newest first, without the balance it started from", lines: [
        "01/03/2026 SPOTIFY USA -11.99 2,872.52", "01/02/2026 PAYROLL ACME 2,000.00 2,884.51", "12/28/2025 NETFLIX.COM -15.49 884.51"
    ]),
    Printed(name: "only some lines with a balance", lines: [
        "Opening balance 900.00", "12/28/2025 NETFLIX.COM -15.49 884.51", "01/02/2026 PAYROLL ACME 2,000.00", "01/03/2026 SPOTIFY USA -11.99"
    ]),
    Printed(name: "dates the ISO way, and an offer that ends later", lines: [
        "Statement period 2025-12-16 to 2026-01-15", "Your 0% rate ends 2026-05-31", "Minimum payment due $35.00", "Credit limit $5,000.00", "Dec 28 NETFLIX.COM 15.49", "Jan 2 PAYMENT -2,000.00", "Jan 3 SPOTIFY USA 11.99"
    ]),
    Printed(name: "an overdrawn account", lines: [
        "Balance brought forward 10.00", "28 Dec 25 DD NETFLIX.COM 15.49 5.49 D", "02 Jan 26 CR PAYROLL ACME 2,000.00 1,994.51", "03 Jan 26 DD SPOTIFY USA 11.99 1,982.52"
    ]),
    Printed(name: "sections with the names one bank gives them", lines: [
        "For the period 12/16/2025 to 01/15/2026", "Deposits and Other Additions", "01/02 PAYROLL ACME 2,000.00", "Banking/Debit Card Withdrawals and Purchases", "12/28 NETFLIX.COM 15.49",
        "Online and Electronic Banking Deductions", "01/03 SPOTIFY USA 11.99"
    ])
]

/// The charges and money in, and how many lines were given up on.
private func read(_ lines: [String]) throws -> (charges: [Charge], unreadable: Int) {
    let printed = try PrintedStatement(lines: lines, today: Day(2026, 6, 1))
    return (printed.hasCharges ? try StatementReader.statement(from: printed).charges.sorted { $0.day < $1.day } : [], printed.unreadable)
}

@Test(arguments: statements.indices) func readsEveryPrintedLayoutTheSameWay(index: Int) throws {
    let (charges, unreadable) = try read(statements[index].lines)
    let name = Comment(rawValue: statements[index].name)
    #expect(unreadable == 0, name)
    #expect(charges.map(\.day) == [Day(2025, 12, 28), Day(2026, 1, 2), Day(2026, 1, 3)], name)
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), -2000, Decimal(string: "11.99")], name)
    #expect(charges.first?.descriptor.contains("NETFLIX.COM") == true, name)
}

private struct Unsettled {
    let lines: [String], amounts: [String], unreadable: Int
}

private let unsettled: [Unsettled] = [
    // No balance to start from, so nothing says which way the first one went.
    Unsettled(lines: ["Date Description Amount Balance", "12/28/2025 PAYROLL ACME 2,000.00 2,884.51", "01/03/2026 SPOTIFY USA 11.99 2,872.52"], amounts: ["11.99"], unreadable: 1),
    // Money out and money in are columns, and a line of text doesn't keep those.
    Unsettled(lines: ["Date Description Debits Credits", "12/28/2025 NETFLIX.COM 15.49", "01/02/2026 PAYROLL ACME 2,000.00"], amounts: [], unreadable: 2),
    // The balance doesn't fit the amount.
    Unsettled(lines: ["Beginning balance 900.00", "12/28/2025 NETFLIX.COM 15.49 884.51", "01/02/2026 HULU 7.99 800.00", "01/03/2026 SPOTIFY USA 11.99 788.01"], amounts: ["15.49", "11.99"], unreadable: 1),
    // 1 234,56, or 234,56 paid to someone whose name ends in 1.
    Unsettled(lines: ["Statement date 15/01/2026", "Withdrawals", "28/12/2025 LOYER DUPONT 1 234,56", "28/12/2025 NETFLIX.COM 15,49"], amounts: ["15.49"], unreadable: 1),
    Unsettled(lines: ["Statement date January 15, 2026", "Withdrawals", "12/28 RENT 1 234.56", "12/28 NETFLIX.COM 15.49"], amounts: ["15.49"], unreadable: 1),
    // Nothing says what the second amount is.
    Unsettled(lines: ["Statement date January 15, 2026", "Withdrawals", "12/28 NETFLIX.COM 15.49 21.30"], amounts: [], unreadable: 1),
    // A heading Tally doesn't know ends the one before it.
    Unsettled(lines: ["Statement date January 15, 2026", "Deposits", "01/02 PAYROLL ACME 2,000.00", "Purchases by phone", "12/28 NETFLIX.COM 15.49", "Fees", "01/15 MONTHLY SERVICE CHARGE 7.00"], amounts: ["-2000", "7.00"], unreadable: 1),
    // Without a balance or a total, the second line may be about anything.
    Unsettled(lines: ["Statement date January 15, 2026", "Purchases", "12/28 NETFLIX.COM", "LOS GATOS CA 15.49", "01/03 SPOTIFY USA 11.99"], amounts: ["11.99"], unreadable: 1),
    // Something beside it, and names that look like something else.
    Unsettled(lines: ["Statement date January 15, 2026", "Purchases", "12/28 NETFLIX.COM 15.49 Did you know?", "12/29 BALANCE MEDITATION APP 69.99", "01/02 - SPOTIFY USA 11.99"], amounts: ["69.99", "11.99"], unreadable: 1),
    // Nothing says which year.
    Unsettled(lines: ["Your 0% rate ends 02/01/2026", "Closing date 01/15/2025", "Purchases", "12/28 NETFLIX.COM 15.49", "01/03/2025 SPOTIFY USA 11.99"], amounts: ["15.49", "11.99"], unreadable: 0),
    Unsettled(lines: ["Purchases", "12/28 NETFLIX.COM 15.49", "01/03/2026 SPOTIFY USA 11.99", "Offer ends 02/01/2025"], amounts: ["11.99"], unreadable: 1),
    // The balance grows with spending, but nothing says this is a card.
    Unsettled(lines: ["Opening balance 100.00", "12/28/2025 NETFLIX.COM 15.49 115.49", "01/02/2026 PAYMENT -100.00 15.49"], amounts: [], unreadable: 2),
    // Money that came back, on a card.
    Unsettled(lines: ["Statement date January 15, 2026", "Minimum payment due $35.00", "Credit limit $5,000.00", "Purchases", "01/02 TARGET RETURN -30.00", "Fees", "01/15 LATE FEE 7.00"], amounts: ["-30", "7.00"], unreadable: 0),
    // An account that can be overdrawn isn't a card.
    Unsettled(lines: ["Statement date January 15, 2026", "Overdraft line of credit", "Minimum payment due $0.00", "Credit limit $500.00", "12/28 NETFLIX.COM -15.49", "01/02 PAYROLL ACME 2,000.00"], amounts: ["15.49", "-2000"], unreadable: 0),
    Unsettled(lines: ["Statement date January 15, 2026", "Minimum payment due $0.00", "Credit limit $500.00", "12/28 NETFLIX.COM -15.49 884.51", "01/02 PAYROLL ACME 2,000.00 2,884.51"], amounts: [], unreadable: 1),
    // Another account begins.
    Unsettled(lines: ["Statement date January 15, 2026", "Withdrawals", "12/28 NETFLIX.COM 15.49", "Primary Share Savings", "01/15 DIVIDEND EARNED 0.45"], amounts: ["15.49"], unreadable: 1)
]

/// What the statement doesn't settle has to be said, never guessed.
@Test(arguments: unsettled.indices) func whatIsNotSettledIsCounted(index: Int) throws {
    let found = try read(unsettled[index].lines)
    let lines = Comment(rawValue: unsettled[index].lines.joined(separator: " | "))
    #expect(found.charges.map(\.amount) == unsettled[index].amounts.map { Decimal(string: $0) }, lines)
    #expect(found.unreadable == unsettled[index].unreadable, lines)
}

/// Amounts that belong to nobody: totals, what is due, what was left each day.
@Test(arguments: [
    ["Beginning balance 900.00", "12/28/2025 NETFLIX.COM 15.49 884.51", "Total withdrawals 15.49 884.51", "Totals $2,000.00 $15.49"],
    ["Statement date January 15, 2026", "Withdrawals", "12/28 NETFLIX.COM 15.49", "Jan 15, 2026 Minimum payment due $35.00", "Jan 15 Total new charges 15.49", "Daily ending balance", "Dec 28 884.51 Jan 2 2,884.51"],
    ["Statement date January 15, 2026", "Purchases", "12/28 NETFLIX.COM 15.49", "EXCHANGE RATE 1.29"],
    ["Closing date 01/15/26", "Minimum payment due $35.00", "Credit limit $5,000.00", "We may take the amount out of your deposit or other asset account the same day", "12/28/25 NETFLIX.COM 15.49", "212-5550100", "STREAMING $15.49"]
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
    #expect(try PrintedStatement(lines: Array(repeating: "12/28/2025 NETFLIX.COM" + amounts, count: 50), today: Day(2026, 6, 1)).hasCharges == false)
}

/// The first page can be all spending, with what came in after it.
@Test func whatComesLateIsKept() throws {
    let spent = (0..<65).map { "12/28 SHOP NUMBER \($0) 20.00" }
    let found = try read(["Statement date January 15, 2026", "Withdrawals"] + spent + ["Deposits", "01/02 PAYROLL ACME 2,000.00"])
    #expect(found.charges.count == 66)
    #expect(found.charges.last?.amount == -2000)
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
