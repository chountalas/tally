import Testing
import TallyCore
@testable import TallySources

private struct Named {
    let name: String, lines: [String], charges: [String]
    var unreadable = 0
}

private let covers = "Statement period December 16, 2025 to January 15, 2026"
private let both = [covers, "Opening balance 900.00", "Total withdrawals 27.48", "Closing balance 872.52"]
private let three = [covers, "Opening balance 900.00", "Total deposits 2,000.00", "Total withdrawals 77.48", "Closing balance 2,822.52"]
private let foreign = [covers, "Opening balance 900.00", "Total withdrawals 28.54", "Closing balance 871.46", "28 Dec NETFLIX.COM 15.49 884.51"]

/// How banks print what a payment was for when that takes more than one line. A name next to
/// the wrong amount finds the wrong subscription, so what can't be told apart has to be counted.
private let layouts: [Named] = [
    Named(name: "the date once a day, and the amount on the second line", lines: three + [
        "28 Dec 25 VIS NETFLIX.COM", "AMSTERDAM 15.49", "VIS SPOTIFY P1234", "STOCKHOLM 11.99 872.52", "02 Jan 26 CR ACME LTD", "SALARY 2,000.00", "05 Jan 26 VIS TESCO STORES", "LONDON 50.00 2,822.52"
    ], charges: ["2025-12-28 VIS NETFLIX.COM AMSTERDAM", "2025-12-28 VIS SPOTIFY P1234 STOCKHOLM", "2026-01-02 CR ACME LTD SALARY", "2026-01-05 VIS TESCO STORES LONDON"]),
    Named(name: "how it was paid, and the name beside the amount below it", lines: three + [
        "28 Dec Contactless Interac purchase - 2039", "NETFLIX.COM 15.49", "Online Banking payment - 8812", "SPOTIFY 11.99 872.52", "2 Jan Payroll Deposit", "ACME 2,000.00", "Contactless Interac purchase - 2040", "LOBLAWS 50.00 2,822.52"
    ], charges: [
        "2025-12-28 Contactless Interac purchase - 2039 NETFLIX.COM", "2025-12-28 Online Banking payment - 8812 SPOTIFY", "2026-01-02 Payroll Deposit ACME", "2026-01-02 Contactless Interac purchase - 2040 LOBLAWS"
    ]),
    Named(name: "the name below, on some of the lines", lines: three + [
        "Dec 28 Point of sale purchase 15.49 884.51", "Opos Netflix.Com Los Gatosca", "Jan 2 Payroll deposit 2,000.00 2,884.51", "Jan 3 Point of sale purchase 11.99 2,872.52", "Opos Spotify Stockholm", "Jan 5 Service charge 50.00 2,822.52"
    ], charges: ["2025-12-28 Opos Netflix.Com Los Gatosca", "2026-01-02 Payroll deposit", "2026-01-03 Opos Spotify Stockholm", "2026-01-05 Service charge"]),
    Named(name: "a number below, and then the name", lines: both + [
        "Dec 28 VISA DEBIT RETAIL PURCHASE 15.49 884.51", "000000123456", "NETFLIX.COM", "Jan 3 VISA DEBIT RETAIL PURCHASE 11.99 872.52", "000000123457", "SPOTIFY"
    ], charges: ["2025-12-28 NETFLIX.COM", "2026-01-03 SPOTIFY"]),
    Named(name: "a name below that starts with a date", lines: both + ["12/28 POS PURCHASE 15.49 884.51", "12/27 NETFLIX.COM LOS GATOS CA", "01/03 POS PURCHASE 11.99 872.52", "01/02 SPOTIFY USA NEW YORK NY"],
          charges: ["2025-12-28 NETFLIX.COM LOS GATOS CA", "2026-01-03 SPOTIFY USA NEW YORK NY"]),
    Named(name: "more about it below", lines: both + ["12/28 Recurring Payment Netflix.Com 15.49 884.51", "Los Gatos CA Card 1234", "1/3 Purchase Spotify 11.99 872.52", "New York NY Card 1234"],
          charges: ["2025-12-28 Recurring Payment Netflix.Com", "2026-01-03 Purchase Spotify"]),
    Named(name: "an exchange rate before the amount", lines: foreign + ["03 Jan SPOTIFY STOCKHOLM", "EUR 11.99 EXCHANGE RATE 1.0884", "13.05 871.46"], charges: ["2025-12-28 NETFLIX.COM", "2026-01-03 SPOTIFY STOCKHOLM"]),
    Named(name: "an exchange rate on the line itself", lines: foreign + ["03 Jan SPOTIFY EUR 11.99 EXCHANGE RATE 1.0884 13.05 871.46"], charges: ["2025-12-28 NETFLIX.COM", "2026-01-03 SPOTIFY"]),
    Named(name: "a page that ends below a name", lines: both + [
        "Dec 28 Point of sale purchase 15.49 884.51", "Opos Netflix.Com", "", "Continued on the next page, Hulu now included with Plus", "", "Jan 3 Point of sale purchase 11.99 872.52", "Opos Spotify"
    ], charges: ["2025-12-28 Opos Netflix.Com", "2026-01-03 Opos Spotify"]),
    Named(name: "the bottom of a page right below a line without a name", lines: both + ["Dec 28 Point of sale purchase 15.49 884.51", "Continued on the next page", "Opos Netflix.Com", "Jan 3 Point of sale purchase 11.99 872.52", "Opos Spotify"],
          charges: ["2026-01-03 Opos Spotify"], unreadable: 1),
    Named(name: "a shop that looks like a date", lines: [covers, "Opening balance 900.00", "Total withdrawals 47.48", "Closing balance 852.52", "Dec 28 NETFLIX.COM 15.49", "Dec 29 Card purchase", "7-11 STORE 20.00", "Jan 3 SPOTIFY 11.99"],
          charges: ["2025-12-28 NETFLIX.COM", "2025-12-29 Card purchase 7-11 STORE", "2026-01-03 SPOTIFY"]),
    // Not to be told apart.
    Named(name: "the name above the date", lines: both + ["NETFLIX.COM", "28 Dec Point of sale purchase 15.49 884.51", "SPOTIFY", "3 Jan Point of sale purchase 11.99 872.52"], charges: [], unreadable: 2),
    Named(name: "no name anywhere", lines: both + ["Dec 28 Point of sale purchase 15.49 884.51", "Jan 3 HULU 11.99 872.52"], charges: ["2026-01-03 HULU"], unreadable: 1)
]

private func iso(_ day: Day) -> String {
    let (year, month, number) = day.components
    return [year, month, number].map { $0 < 10 ? "0\($0)" : "\($0)" }.joined(separator: "-")
}

@Test(arguments: layouts.indices) func everyChargeKeepsItsOwnName(index: Int) throws {
    let printed = try PrintedStatement(lines: layouts[index].lines, today: Day(2026, 6, 1)), name = Comment(rawValue: layouts[index].name)
    #expect(printed.entries.sorted { $0.day < $1.day }.map { "\(iso($0.day)) \($0.text)" } == layouts[index].charges, name)
    #expect(printed.unreadable == layouts[index].unreadable, name)
}
