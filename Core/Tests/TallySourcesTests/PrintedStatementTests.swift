import CoreText
import Foundation
import Testing
import TallyCore
@testable import TallySources

private struct Printed {
    let name: String
    let lines: [String]
}

private let account = ["Statement period December 16, 2025 to January 15, 2026", "Opening balance 900.00", "Total deposits 2,000.00", "Total withdrawals 27.48", "Closing balance 2,872.52"]
private let card = ["Closing date January 15, 2026", "Previous balance $2,500.00", "Payments and credits -$2,000.00", "Purchases +$27.48", "New balance $527.48"]

/// Netflix on Dec 28 2025, Spotify on Jan 3 2026 and money that came in, as different banks print them.
private let statements = [
    Printed(name: "a balance on every line", lines: account + ["12/28 NETFLIX.COM -15.49 884.51", "01/02 PAYROLL ACME 2,000.00 2,884.51", "01/03 SPOTIFY USA -11.99 2,872.52"]),
    Printed(name: "only the balance says which way it went", lines: account + ["28 Dec NETFLIX.COM 15.49 884.51", "02 Jan PAYROLL ACME 2,000.00 2,884.51", "03 Jan SPOTIFY USA 11.99 2,872.52"]),
    Printed(name: "empty columns with a zero or a dash", lines: account + ["12/28 NETFLIX.COM 15.49 0.00 884.51", "01/02 PAYROLL ACME - 2,000.00 2,884.51", "01/03 SPOTIFY USA 11.99 0.00 2,872.52"]),
    Printed(name: "the balance once a day", lines: account + ["12/28 NETFLIX.COM 15.49 884.51", "1/2 PAYROLL ACME 2,000.00", "1/3 SPOTIFY USA 11.99 2,872.52"]),
    Printed(name: "the balance once a day, and the last one at the end", lines: account.dropLast() + ["12/28 NETFLIX.COM 15.49 884.51", "1/2 PAYROLL ACME 2,000.00", "1/3 SPOTIFY USA 11.99", "Closing balance 2,872.52"]),
    Printed(name: "newest first", lines: [
        "Closing balance 2,872.52", "03/01/2026 SPOTIFY USA 11.99 2,872.52", "02/01/2026 PAYROLL ACME 2,000.00 2,884.51", "28/12/2025 NETFLIX.COM 15.49 884.51", "Opening balance 900.00", "Paid out 27.48"
    ]),
    Printed(name: "dates and amounts with dots", lines: [
        "Opening balance 900,00", "28.12.2025 NETFLIX.COM 15,49 884,51", "02.01.2026 PAYROLL ACME 2.000,00 2.884,51", "03.01.2026 SPOTIFY USA 11,99 2.872,52", "Closing balance 2.872,52", "Money in 2.000,00"
    ]),
    Printed(name: "the amount on the next line, and page breaks", lines: [
        "Statement from December 16, 2025 to January 15, 2026", "Balance brought forward 900.00", "28 Dec Contactless purchase - 2039", "NETFLIX.COM 15.49 884.51", "Balance carried forward 884.51",
        "15 January 2026 Mr J Smith", "Late fee $35.00", "Balance brought forward 884.51", "2 Jan PAYROLL ACME 2,000.00 2,884.51", "3 Jan Online payment - 8812", "SPOTIFY USA 11.99 2,872.52", "Closing balance 2,872.52", "Total paid out £27.48"
    ]),
    Printed(name: "the name below the amount", lines: account + ["28 Dec Point of sale purchase 15.49 884.51", "Opos NETFLIX.COM Los Gatosca", "2 Jan Payroll dep. 2,000.00 2,884.51", "Acme Inc", "3 Jan Point of sale purchase 11.99 2,872.52", "Opos Spotify Stockholm"]),
    Printed(name: "the amount before the name", lines: account + ["Deposits and other additions", "01/02 2,000.00 PAYROLL ACME", "Withdrawals and other subtractions", "12/28 15.49 NETFLIX.COM CA", "01/03 11.99 SPOTIFY USA", "Daily balances", "12/28 884.51 01/02 2,884.51"]),
    Printed(name: "an overdrawn account", lines: [
        "Balance brought forward 10.00", "28 Dec 25 DD NETFLIX.COM 15.49 5.49 D", "02 Jan 26 CR PAYROLL ACME 2,000.00 1,994.51", "03 Jan 26 DD SPOTIFY USA 11.99 1,982.52", "Statement date 15 January 2026", "Closing balance 1,982.52", "Payments In 2,000.00"
    ]),
    Printed(name: "a card with what is owed after each line", lines: card + ["12/28 NETFLIX.COM 15.49 2,515.49", "01/02 PAYMENT -2,000.00 515.49", "01/03 SPOTIFY USA 11.99 527.48"]),
    Printed(name: "a card, payments with a minus", lines: [
        "Opening/Closing Date 12/16/25 - 01/15/26", "Previous Balance $2,500.00", "Payment, Credits -$2,000.00", "Purchases +$27.48", "Fees Charged $0.00", "New Balance $527.48", "PAYMENTS AND OTHER CREDITS",
        "01/02 Payment Thank You-Mobile -2,000.00", "PURCHASE", "12/28 NETFLIX.COM 866-579-7172 CA 15.49", "01/03 01/04 SPOTIFY USA 877-7781161 NY 11.99", "01/04 EURO", "10.99 X 1.090991811 (EXCHG RATE)", "Total fees charged in 2026 $0.00"
    ]),
    Printed(name: "a card with interest that has no date", lines: [
        "Closing Date 01/15/26", "late fee of up to Previous Balance $2,500.00", "Minimum Payment Due $35.00", "Credit Limit $5,000.00", "New Balance $531.48", "01/02/26* ONLINE PAYMENT - THANK YOU -$2,000.00", "12/28/25 NETFLIX.COM CA $15.49",
        "408-540-3700", "MOVIES $15.49", "01/03/26 SPOTIFY USA", "STREAMING $11.99", "Interest Charge on Purchases $4.00"
    ]),
    Printed(name: "a card with CR", lines: ["Statement date Jan 15, 2026", "Balance from last statement £2,500.00", "Dec 28 NETFLIX.COM £15.49", "Jan 2 PAYMENT RECEIVED £2,000.00 CR", "Jan 3 SPOTIFY USA £11.99", "Your new balance £527.48"]),
    Printed(name: "a card with a loose minus, and names for its parts that Tally doesn't know", lines: card + ["Payments, Credits and Adjustments", "Jan 2 ONLINE PYMT - $2,000.00", "SAM SMITH #1234: Transactions", "Dec 28 NETFLIX.COM $15.49", "Jan 3 SPOTIFY USA $11.99"]),
    Printed(name: "a card with cash back before the amount", lines: ["Dec 16 - Jan 15, 2026"] + card.dropFirst() + ["12/28/2025 NETFLIX.COM 1% $0.15 $15.49", "01/02/2026 ACH Deposit Internet transfer -$2,000.00", "01/03/2026 SPOTIFY USA 2% $0.24 $11.99"]),
    Printed(name: "a card with payments in a part of their own, without a sign", lines: card + ["Payments", "1234 01/02 PAYMENT 2,000.00", "Purchases", "1234 12/28 NETFLIX.COM 15.49", "1234 01/03 SPOTIFY USA 11.99"]),
    Printed(name: "an account in parts", lines: account + ["Deposits and other additions", "01/02/26 PAYROLL ACME 2,000.00", "Withdrawals and other subtractions", "12/28/25 NETFLIX.COM 15.49", "01/03/26 SPOTIFY USA 11.99", "Daily ending balances", "12/28 884.51 01/03 2,872.52"]),
    Printed(name: "an account in parts, with a minus for money out", lines: account + ["Deposits and other additions", "01/02/26 PAYROLL ACME 2,000.00", "Withdrawals and other subtractions", "12/28/25 NETFLIX.COM -15.49", "01/03/26 SPOTIFY USA -11.99"]),
    Printed(name: "an account that prints what it covers in full, and an offer that ends later", lines: [
        "Statement period 2025-12-16 to 2026-01-15", "Billing rights notice revised 06/30/2025", "Your 0% rate ends 2026-05-31"
    ] + account.dropFirst() + ["Dec 28 NETFLIX.COM -15.49", "Jan 2 PAYROLL ACME +2,000.00", "Jan 3 SPOTIFY USA -11.99"])
]

@Test(arguments: statements.indices) func readsEveryPrintedLayoutTheSameWay(index: Int) throws {
    let printed = try PrintedStatement(lines: statements[index].lines, today: Day(2026, 6, 1))
    let name = Comment(rawValue: statements[index].name)
    #expect(printed.unreadable == 0, name)
    #expect(printed.isWhole, name)
    let charges = try StatementReader.statement(from: printed).charges.sorted { $0.day < $1.day }
    #expect(charges.map(\.day) == [Day(2025, 12, 28), Day(2026, 1, 2), Day(2026, 1, 3)], name)
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), -2000, Decimal(string: "11.99")], name)
    #expect(charges.first?.descriptor.contains("NETFLIX.COM") == true, name)
}

private struct Unsettled {
    let name: String, lines: [String], amounts: [String]
    var unreadable = 0, isWhole = false
}

private let covers = ["Statement period December 16, 2025 to January 15, 2026"]

/// Statements that were once read wrong without a word. What comes out has to be right, and Tally has to say that something is missing.
private let unsettled: [Unsettled] = [
    // Which way is out.
    Unsettled(name: "a loan", lines: covers + ["Opening balance 10,000.00", "12/28 PAYMENT 500.00 9,500.00", "01/02 ADVANCE 200.00 9,700.00", "Closing balance 9,700.00"], amounts: [], unreadable: 2),
    Unsettled(name: "a loan with what each payment was made of", lines: covers + ["Opening balance 10,000.00", "12/28 PAYMENT 500.00 100.00 400.00 9,600.00", "Closing balance 9,600.00"], amounts: [], unreadable: 1),
    Unsettled(name: "a card that doesn't say so", lines: covers + ["Opening balance 984.51", "12/28 NETFLIX.COM 15.49 1,000.00", "01/02 PAYMENT 1,000.00 0.00", "Closing balance 0.00"], amounts: [], unreadable: 2),
    Unsettled(name: "an account that prints what a card does", lines: covers + ["Minimum payment due $0.00", "Credit limit $500.00", "Opening balance 884.51", "01/02 PAYROLL ACME 2,000.00 2,884.51", "Closing balance 2,884.51"], amounts: [], unreadable: 1),
    Unsettled(name: "one refund says nothing about the rest", lines: covers + ["Opening balance 100.00", "12/28 SHOP 10.00", "12/29 STORE 20.00", "01/02 NETFLIX.COM REFUND -15.49", "Closing balance 114.51"], amounts: [], unreadable: 3),
    Unsettled(name: "totals that disagree with a known mark", lines: account + ["12/28 NETFLIX.COM 15.49 CR 884.51", "01/02 PAYROLL ACME 2,000.00 2,884.51", "01/03 SPOTIFY USA 11.99 2,872.52"], amounts: [], unreadable: 3),
    Unsettled(name: "money that went back in a part about spending", lines: covers + ["Opening balance 900.00", "Deposits 2,000.00", "Closing balance 2,930.00", "Deposits", "01/02 PAYROLL ACME 2,000.00", "Withdrawals", "12/28 HULU REVERSAL -30.00"], amounts: ["-2000"], unreadable: 1),
    Unsettled(name: "a plus where the balance fell, without balances on the lines", lines: covers + ["Opening balance 100.00", "Total withdrawals 10.00", "12/28 NETFLIX.COM +10.00", "Closing balance 90.00"], amounts: [], unreadable: 1),
    Unsettled(name: "a total that belongs to another account", lines: covers + [
        "Opening balance 100.00", "12/28 STORE 10.00 90.00", "Total withdrawals 10.00", "Closing balance 90.00", "Opening balance 200.00", "12/29 CASH DEPOSIT 10.00 210.00", "Closing balance 210.00"
    ], amounts: ["10"], unreadable: 1),
    Unsettled(name: "an account that starts with what the one before it ended with", lines: covers + [
        "Opening balance 100.00", "12/28 STORE 10.00 DR 110.00", "Closing balance 110.00", "Opening balance 110.00", "12/29 PAYROLL ACME 30.00 140.00", "Closing balance 140.00"
    ], amounts: ["10"], unreadable: 1),
    Unsettled(name: "two that both start with nothing", lines: covers + [
        "Balance forward 0.00", "12/28 STORE 10.00 10.00", "12/30 PAYMENT 10.00 0.00", "Total purchases 10.00", "Closing balance 0.00",
        "Balance forward 0.00", "12/29 PAYROLL ACME 10.00 10.00", "Closing balance 10.00"
    ], amounts: [], unreadable: 3),
    // What was left out.
    Unsettled(name: "a balance that doesn't fit", lines: account + ["12/28 NETFLIX.COM 15.49 884.51", "01/02 HULU 7.99 800.00", "01/03 SPOTIFY USA 11.99 788.01"], amounts: ["15.49", "11.99"], unreadable: 1),
    Unsettled(name: "a plus where the balance fell", lines: covers + ["Opening balance 100.00", "Paid out 20.00", "12/28 NETFLIX.COM 10.00 90.00", "12/29 HULU 10.00 80.00", "12/30 STORE +5.00 75.00", "Closing balance 75.00"], amounts: ["10", "10"], unreadable: 1),
    Unsettled(name: "a page that is missing", lines: account + ["12/28 NETFLIX.COM 15.49 884.51", "01/02 PAYROLL ACME 2,000.00 2,884.51"], amounts: ["15.49", "-2000"]),
    Unsettled(name: "a payment that is missing, twice the next purchase", lines: [
        "Closing date January 15, 2026", "Minimum payment due $5.00", "Credit limit $500.00", "Previous balance 123.45", "Payments 100.00", "Purchases 80.00", "New balance 103.45", "12/29 STORE 50.00 73.45", "01/02 SHOP 30.00 103.45"
    ], amounts: ["-50", "30"]),
    Unsettled(name: "a line that is missing, without balances", lines: account + ["12/28 NETFLIX.COM -15.49", "01/02 PAYROLL ACME 2,000.00"], amounts: [], unreadable: 2),
    Unsettled(name: "no balance to start from", lines: covers + ["12/28 PAYROLL ACME 2,000.00 2,884.51", "01/03 SPOTIFY USA 11.99 2,872.52", "Closing balance 2,872.52", "Withdrawals 11.99"], amounts: ["11.99"], unreadable: 1),
    Unsettled(name: "two of the same, and no way to tell which came first", lines: covers + ["12/28 NETFLIX.COM 15.49 884.51", "12/28 NETFLIX.COM 15.49 869.02", "Closing balance 869.02", "Withdrawals 30.98"], amounts: [], unreadable: 2),
    Unsettled(name: "another account that is empty but for one line", lines: covers + [
        "Opening balance 2,515.49", "12/28 NETFLIX.COM 15.49 2,500.00", "Closing balance 2,500.00", "Total withdrawals 15.49", "Opening balance 1,500.00", "12/29 TRANSFER 500.00 2,000.00", "Closing balance 2,000.00"
    ], amounts: [], unreadable: 2),
    Unsettled(name: "a total between two accounts, for money that came into the second one", lines: covers + [
        "Beginning balance 900.00", "12/28 PAYROLL ACME 2,000.00 2,900.00", "12/29 TRANSFER TO SAVINGS 500.00 2,400.00", "Ending balance 2,400.00", "Total deposits 500.00",
        "Beginning balance 1,000.00", "12/29 TRANSFER FROM CHECKING 500.00 1,500.00", "Ending balance 1,500.00"
    ], amounts: [], unreadable: 3),
    Unsettled(name: "what comes back every month, listed again", lines: account + ["Transactions", "12/28 NETFLIX.COM -15.49", "01/02 PAYROLL ACME 2,000.00", "01/03 SPOTIFY USA -11.99", "Recurring charges", "12/28 NETFLIX.COM 15.49"], amounts: ["15.49", "-2000", "11.99"]),
    // Which day it was.
    Unsettled(name: "01/05 can be in May", lines: ["Statement date 03/05/2026", "Opening balance 100.00", "Withdrawals 30.00", "01/05 NETFLIX.COM 10.00 90.00", "02/05 NETFLIX.COM 10.00 80.00", "03/05 NETFLIX.COM 10.00 70.00", "Closing balance 70.00"], amounts: [], unreadable: 3),
    Unsettled(name: "two years it can be", lines: covers + ["Statement date January 14, 2025", "Opening balance 900.00", "12/28 NETFLIX.COM 15.49 884.51", "Withdrawals 15.49", "Closing balance 884.51"], amounts: [], unreadable: 1),
    Unsettled(name: "a month that was misread", lines: account + ["Dec 28 NETFLIX.COM 15.49 884.51", "Jan 2 PAYROLL ACME 2,000.00 2,884.51", "lan 3 SPOTIFY USA 11.99 2,872.52"], amounts: ["15.49", "-2000"], unreadable: 1),
    Unsettled(name: "two statements that write their dates in different ways", lines: [
        "Statement period April 10, 2026 to May 10, 2026", "Opening balance 100.00", "Withdrawals 10.00", "04/22/26 STORE 10.00 90.00", "Closing balance 90.00",
        "Statement date 10/02/2025", "Opening balance 500.00", "Withdrawals 5.00", "14 Jan SHOP 5.00 495.00", "Closing balance 495.00"
    ], amounts: ["5", "10"]),
    Unsettled(name: "no year at all", lines: ["Opening balance 900.00", "12/28 NETFLIX.COM 15.49 884.51", "Withdrawals 15.49", "Closing balance 884.51"], amounts: [], unreadable: 1)
]

@Test(arguments: unsettled.indices) func whatIsNotSettledIsSaid(index: Int) throws {
    let printed = try PrintedStatement(lines: unsettled[index].lines, today: Day(2026, 6, 1))
    let name = Comment(rawValue: unsettled[index].name)
    #expect(printed.entries.sorted { $0.day < $1.day }.map { "\($0.amount)" } == unsettled[index].amounts, name)
    #expect(printed.unreadable == unsettled[index].unreadable, name)
    #expect(printed.isWhole == unsettled[index].isWhole, name)
}

@Test func aStatementOfAWholeYearKeepsItsDaysInOrder() throws {
    let months = (1...12).map { "03/\($0 < 10 ? "0" : "")\($0) NETFLIX.COM 10.00 \(900 - $0 * 10).00" }
    let lines = ["Annual statement 1 January 2025 to 31 December 2025", "Opening balance 900.00", "Total paid out 120.99", "13/12 APPLE.COM/BILL .99 779.01", "Closing balance 779.01"]
    let printed = try PrintedStatement(lines: Array(lines.prefix(3)) + months + lines.suffix(2), today: Day(2026, 6, 1))
    #expect(printed.entries.map(\.day) == (1...12).map { Day(2025, $0, 3) } + [Day(2025, 12, 13)])
    #expect(printed.entries.last?.amount == Decimal(string: "0.99"))
    #expect(printed.isWhole)
}

@Test func anOfferThatLastsAYearDoesNotSetTheYear() throws {
    let offers = ["Promotional offer for transactions from January 15, 2025 to January 14, 2026", "Balance transfers from January 15, 2025 to January 14, 2026"]
    for (made, offer) in [("Statement closing date January 28, 2026", offers[0]), ("Statement closing date January 28, 2026", offers[1]), ("New balance as of 01/28/2026 $888.01", offers[1])] {
        let lines = [made, offer, "Opening balance 900.00", "01/25 SPOTIFY 11.99 888.01", "Withdrawals 11.99", "Closing balance 888.01"]
        #expect(try PrintedStatement(lines: lines, today: Day(2026, 6, 1)).entries.map(\.day) == [Day(2026, 1, 25)])
    }
}

/// What a line opens with, when it looks like something else.
@Test func namesAndDatesStayApart() throws {
    let lines = covers + [
        "Opening balance 1,000.00", "Dec 28 2015 MAIN ST -100.00", "Dec 29 1999 BROADWAY DELI -10.00", "Dec 30 24 HOUR FITNESS -20.00", "Dec 31 BALANCE MEDITATION APP -30.00", "Jan 2 TOTAL FITNESS -40.00",
        "Jan 3 1023 -50.00", "Jun 30 PROMOTIONAL PURCHASE 1,500.00", "Closing balance 750.00", "Checks and debits 250.00"
    ]
    let printed = try PrintedStatement(lines: lines, today: Day(2026, 6, 1))
    #expect(printed.entries.map(\.text) == ["2015 MAIN ST", "1999 BROADWAY DELI", "24 HOUR FITNESS", "BALANCE MEDITATION APP", "TOTAL FITNESS", "1023"])
    #expect(printed.entries.map(\.day) == [Day(2025, 12, 28), Day(2025, 12, 29), Day(2025, 12, 30), Day(2025, 12, 31), Day(2026, 1, 2), Day(2026, 1, 3)])
    #expect(printed.entries.map(\.amount) == [100, 10, 20, 30, 40, 50])
    #expect(printed.isWhole)
}

@Test func aCurrencyPrintedByTheAmountIsKept() throws {
    let lines = covers + ["Opening balance 0.00", "12/28 NETFLIX.COM CAD 15.49", "12/29 SPOTIFY £11.99", "12/30 DEEPL €10.00", "12/31 NETFLIX.COM GBP 11.99 15.49", "01/02 PAYMENT 20.00 CR", "01/03 HULU 8.00 AUD", "01/04 CRAVE 5.00 USD 7.00 CAD", "Closing balance 47.97"]
    let charges = try StatementReader.statement(from: PrintedStatement(lines: lines, today: Day(2026, 6, 1))).charges.sorted { $0.day < $1.day }
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99"), 10, Decimal(string: "15.49"), -20, 8, 7])
    #expect(charges.prefix(3).map(\.currency) == ["CAD", "GBP", "EUR"])
    #expect(charges.suffix(2).map(\.currency) == ["AUD", "CAD"])
}

/// Searching one for amounts over and over once took minutes.
@Test(.timeLimit(.minutes(1))) func aLineOfNothingButAmountsIsPassedOver() throws {
    let amounts = String(repeating: " 1.11", count: 20_000)
    #expect(try PrintedStatement(lines: Array(repeating: "12/28/2025 NETFLIX.COM" + amounts, count: 50), today: Day(2026, 6, 1)).hasCharges == false)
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
    draw("Statement closing date 01/15/2026", x: 40, y: 760)
    for (row, line) in [("Previous balance", "100.00"), ("Total purchases", "27.48"), ("New balance", "127.48")].enumerated() {
        draw(line.1, x: 520, y: 660 - CGFloat(row) * 16)
        draw(line.0, x: 40, y: 660 - CGFloat(row) * 16)
    }
    for (row, amount) in ["15.49", "11.99"].enumerated() { draw(amount, x: 520, y: 700 - CGFloat(row) * 16) }
    for (row, name) in ["NETFLIX.COM", "SPOTIFY USA"].enumerated() { draw(name, x: 120, y: 700 - CGFloat(row) * 16) }
    for (row, day) in ["12/28", "01/03"].enumerated() { draw(day, x: 40, y: 700 - CGFloat(row) * 16) }
    context.endPDFPage()
    context.closePDF()

    let statement = try await StatementReader.readPDF(data as Data), charges = statement.charges
    #expect(statement.isWhole)
    #expect(charges.map(\.descriptor) == ["NETFLIX.COM", "SPOTIFY USA"])
    #expect(charges.map(\.day) == [Day(2025, 12, 28), Day(2026, 1, 3)])
    #expect(charges.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99")])
}
