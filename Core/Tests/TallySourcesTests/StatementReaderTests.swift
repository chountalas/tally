import Foundation
import Testing
import TallyCore
@testable import TallySources

private func read(_ text: String) throws -> [Charge] {
    try StatementReader.read(Data(text.utf8)).charges
}

private struct Layout {
    let name: String
    let text: String
}

/// The same three lines as different banks export them: Netflix on Jan 3,
/// Spotify on Jan 15, and a salary on Jan 20 (all 2026).
private let layouts = [
    Layout(name: "signed amounts, type words", text: """
        Details,Posting Date,Description,Amount,Type,Balance,Check or Slip #
        DEBIT,01/03/2026,"NETFLIX.COM 866-579",-15.49,DEBIT_CARD,900.10,,
        DEBIT,01/15/2026,"SPOTIFY USA",-11.99,DEBIT_CARD,888.11,,
        CREDIT,01/20/2026,"PAYROLL ACME",2000.00,ACH_CREDIT,2888.11,,
        """),
    Layout(name: "card, spending positive", text: """
        Date,Description,Amount
        01/20/2026,ONLINE PAYMENT - THANK YOU,-2000.00
        01/15/2026,SPOTIFY USA,11.99
        01/03/2026,NETFLIX.COM,15.49
        """),
    Layout(name: "debit and credit columns", text: """
        Transaction Date,Posted Date,Card No.,Description,Category,Debit,Credit
        2026-01-20,2026-01-21,1234,PAYMENT,Payment/Credit,,2000.00
        2026-01-15,2026-01-16,1234,SPOTIFY USA,Entertainment,11.99,
        2026-01-03,2026-01-04,1234,NETFLIX.COM,Entertainment,15.49,
        """),
    Layout(name: "no headings, separate columns", text: """
        01/20/2026,PAYROLL,,2000.00,2873.00
        01/15/2026,SPOTIFY,11.99,,873.00
        01/03/2026,NETFLIX.COM,15.49,,884.99
        """),
    Layout(name: "preamble, compact dates", text: """
        Following data is valid as of 20260122 (Year/Month/Day)

        First Bank Card,Transaction Type,Date Posted, Transaction Amount,Description
        '500012',DEBIT,20260103,-15.49,[PR]NETFLIX.COM
        '500012',DEBIT,20260115,-11.99,[PR]SPOTIFY
        '500012',CREDIT,20260120,2000.0,[DN]PAYROLL
        """),
    Layout(name: "European", text: """
        Datum;Payee;Betrag;Currency
        20.01.2026;Arbeitgeber GmbH;2.000,00 €;EUR
        15.01.2026;Spotify AB;-11,99 €;EUR
        03.01.2026;Netflix International;-15,49 €;EUR
        """),
    Layout(name: "unsigned with a type column", text: """
        "Date","Description","Original Description","Amount","Transaction Type","Category","Account Name"
        "1/20/2026","Payroll","ACME PAYROLL","2000.00","credit","Income","CHECKING"
        "1/15/2026","Spotify","SPOTIFY USA","11.99","debit","Music","CHECKING"
        "1/03/2026","Netflix","NETFLIX.COM","15.49","debit","Movies","CHECKING"
        """),
    Layout(name: "one column per currency", text: """
        "Account Type","Account Number","Transaction Date","Cheque Number","Description 1","Description 2","CAD$","USD$"
        Chequing,0001-23,1/3/2026,,"NETFLIX.COM","",-15.49,,
        Chequing,0001-23,1/15/2026,,"SPOTIFY","",-11.99,,
        Chequing,0001-23,1/20/2026,,"PAYROLL","",2000.00,,
        """)
]

struct StatementReaderTests {
    @Test(arguments: layouts.indices) func readsEveryLayoutTheSameWay(index: Int) throws {
        let layout = layouts[index]
        let charges = try read(layout.text).sorted { $0.day < $1.day }
        #expect(charges.map(\.day) == [Day(2026, 1, 3), Day(2026, 1, 15), Day(2026, 1, 20)], "\(layout.name)")
        #expect(charges.map(\.amount) == [Decimal(string: "15.49"), Decimal(string: "11.99"), -2000], "\(layout.name)")
        #expect(charges.first?.descriptor.lowercased().contains("netflix") == true, "\(layout.name)")
    }

    @Test func dayFirstDatesAreWorkedOutFromTheirOrder() throws {
        let charges = try read("Date,Description,Amount\n01/02/2026,NETFLIX,-1.00\n02/02/2026,SPOTIFY,-1.00\n05/02/2026,HULU,-1.00\n")
        #expect(charges.map(\.day) == [Day(2026, 2, 1), Day(2026, 2, 2), Day(2026, 2, 5)])
    }

    @Test func overlappingFilesGiveTheSameLineTheSameID() throws {
        let january = try read("Date,Description,Amount\n2026-01-03,NETFLIX,-15.49\n2026-01-03,NETFLIX,-15.49\n2026-01-09,\"A \"\"B\"\", C\",-3.00\n")
        let later = try read("Date,Description,Amount\n2026-01-09,\"A \"\"B\"\", C\",-3.00\n\"\"\n\"2026-02-03\",NETFLIX,-15.49\n")
        #expect(later.count == 2)
        #expect(Set(january.map(\.id)).count == 3)
        #expect(january.last?.id == later.first?.id)
        #expect(january.last?.descriptor == "A \"B\", C")
    }

    @Test func readsQuickenDownloads() throws {
        let charges = try read("""
            OFXHEADER:100
            <OFX><CURDEF>CAD<BANKACCTFROM><ACCTID>000123456789</BANKACCTFROM>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260103120000[-5:EST]<TRNAMT>-15.49<FITID>1<NAME>AT&amp;T *BILL<MEMO>WIRELESS</STMTTRN>
            <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20260120<TRNAMT>2000.00<FITID>2<NAME>PAYROLL</STMTTRN></OFX>
            """)
        #expect(charges.map(\.amount) == [Decimal(string: "15.49"), -2000])
        #expect(charges.first?.descriptor == "AT&T *BILL")
        #expect(charges.first?.currency == "CAD")
        #expect(charges.first?.account == "•••• 6789")
    }

    @Test func keepsOnlyTheEndOfAnAccountNumber() throws {
        let charges = try read("Date,Description,Amount,Account Number\n2026-01-03,NETFLIX,-1.00,4500 1234 5678 9010\n2026-01-04,HULU,-1.00,Joint 22\n")
        #expect(charges.map(\.account) == ["•••• 9010", "Joint 22"])
    }

    @Test func refusesFilesThatAreNotStatements() {
        #expect(throws: StatementReader.Failure.empty) { try read("") }
        #expect(throws: StatementReader.Failure.notAStatement) { try read("Name,Email\nA,b@example.com\n") }
        // A quote that never closes would quietly hide every line after it.
        let unclosed = "Date,Description,Amount\n2026-01-03,NETFLIX,-1.00\n2026-01-04,\"HULU,-1.00\n"
        for lines in [3, 2000] {
            #expect(throws: StatementReader.Failure.unreadable) { try read(unclosed + String(repeating: "2026-01-05,HULU,-1.00\n", count: lines)) }
        }
        #expect(throws: StatementReader.Failure.unreadable) { try StatementReader.read(Data([0x50, 0x4B, 0x03, 0x04, 1, 2, 3])) }
    }
}
