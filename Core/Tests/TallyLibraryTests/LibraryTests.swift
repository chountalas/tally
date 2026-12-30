import Foundation
import Testing
@testable import TallyCore
@testable import TallyLibrary

private let today = Day(2026, 6, 15)

private func charge(_ day: Day, _ amount: String, _ line: String, prefix: String = "a") -> Charge {
    Charge(id: "\(prefix)-\(line)-\(day.number)", day: day, amount: Decimal(string: amount) ?? 0, descriptor: line, account: "card")
}

private func monthly(_ count: Int, ending: Day, _ amount: String, _ line: String, prefix: String = "a") -> [Charge] {
    (0..<count).map { charge(ending.adding(months: -$0), amount, line, prefix: prefix) }
}

private func pick(_ name: String, _ amount: String? = nil, _ cadence: Cadence? = nil, currency: String = "USD") -> Plan {
    Plan(name: name, amount: amount.flatMap { Decimal(string: $0) }, currency: currency, cadence: cadence, nextDay: nil, added: today)
}

private func library(_ charges: [Charge], kind: Source.Kind = .bank) -> (Library, UUID) {
    var library = Library()
    let source = Source(kind: kind, name: "Test", added: today)
    library.add(source)
    library.record(charges: charges, from: source.id, today: today)
    return (library, source.id)
}

struct LibraryTests {
    /// An answer or correction must never be lost to a later update.
    @Test func answersSurviveNewData() throws {
        var (library, source) = library(
            monthly(4, ending: Day(2026, 5, 20), "17.99", "NETFLIX.COM") + monthly(5, ending: Day(2026, 5, 28), "42.00", "HARLOW AND FINCH")
        )
        let netflix = try #require(library.plans.first { $0.name == "Netflix" })
        let question = try #require(library.questions(on: today).first)
        library.update(netflix.id) { $0.edits.notes = "Shared with Sam" }
        library.remove(question.id)

        library.record(
            charges: [charge(Day(2026, 6, 20), "19.99", "NETFLIX.COM"), charge(Day(2026, 6, 28), "42.00", "HARLOW AND FINCH"), charge(Day(2025, 11, 28), "42.00", "HARLOW AND FINCH")],
            from: source, today: Day(2026, 6, 30)
        )
        #expect(library.plans.count == 2)
        #expect(library.plans.first { $0.id == netflix.id }?.edits.notes == "Shared with Sam")
        #expect(library.plans.first { $0.id == netflix.id }?.amount == Decimal(string: "19.99"))
        #expect(library.questions(on: Day(2026, 6, 30)).isEmpty)
        #expect(library.plans.first { $0.id == question.id }?.isListed == false)
    }

    @Test func removingASourceRemovesWhatItFoundButNotYourOwnEntries() {
        var (library, source) = library(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"))
        library.add(Plan(name: "Pottery studio", amount: 80, currency: "USD", cadence: .monthly, nextDay: Day(2026, 6, 20), category: "Other", added: today))
        library.removeSource(source)
        library.refresh(today: today)
        #expect(library.plans.map(\.name) == ["Pottery studio"])
    }

    /// An old export and a new bank feed usually cover some of the same months.
    @Test func aChargeInTwoPlacesCountsOnce() {
        var (library, _) = library(monthly(3, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM", prefix: "feed"))
        let file = Source(kind: .file, name: "old.csv", added: today)
        library.add(file)
        library.record(charges: monthly(8, ending: Day(2026, 6, 4), "17.99", "Netflix.com 866-579-7172", prefix: "file"), from: file.id, today: today)
        let again = Source(kind: .file, name: "old.ofx", added: today)
        library.add(again)
        library.record(charges: monthly(8, ending: Day(2026, 6, 4), "17.99", "NETFLIX.COM", prefix: "ofx"), from: again.id, today: today)
        #expect(library.charges.count == 8)
        #expect(library.plans.count == 1)
        #expect(library.history(months: 2, today: today).map(\.total) == [Decimal(string: "17.99"), Decimal(string: "17.99")])
    }

    @Test func answersSurviveABankFeedReplacingAFile() {
        let lines = [("17.99", "NETFLIX.COM", 3), ("42.00", "HARLOW AND FINCH", 11)]
        func charges(prefix: String, later days: Int) -> [Charge] {
            lines.flatMap { monthly(5, ending: Day(2026, 6, $0.2 + days), $0.0, $0.1, prefix: prefix) }
        }
        var (library, _) = library(charges(prefix: "file", later: 0), kind: .file)
        for plan in library.plans { library.remove(plan.id) }
        let bank = Source(kind: .bank, name: "Bank", added: today)
        library.add(bank)
        library.record(charges: charges(prefix: "feed", later: 1), from: bank.id, today: today)
        #expect(library.plans.map(\.decision) == [.dismissed, .dismissed])
    }

    /// The bank shows $19.43 with tax; the receipt says $17.99.
    @Test func aTaxedPaymentIsSpentOnce() {
        var (library, source) = library(monthly(3, ending: Day(2026, 6, 3), "19.43", "NETFLIX.COM"))
        let mail = [4, 5, 6].map { month in
            BillingEvent(
                id: "mail-\(month)", day: Day(2026, month, 2), kind: .charge, merchant: "Netflix", serviceID: "netflix", amount: Decimal(string: "17.99"), currency: "USD",
                cadence: .monthly, provesRecurring: true, isSenderVerified: true, subject: "Receipt"
            )
        }
        library.record(mail: mail, from: source, today: today)
        #expect(library.history(months: 3, today: today).map(\.total) == Array(repeating: Decimal(string: "19.43"), count: 3))
    }

    /// Work mail that is passed on to Gmail is in both, and only Gmail checked who sent it.
    @Test(arguments: [[true, false], [false, true]])
    func anEmailInTwoAccountsKeepsItsCheckedSender(copies: [Bool]) {
        var (library, source) = library([])
        let mail = copies.map {
            BillingEvent(
                id: "receipt", day: Day(2026, 6, 2), kind: .charge, merchant: "Netflix", serviceID: "netflix", amount: Decimal(string: "17.99"), currency: "USD",
                cadence: .monthly, provesRecurring: true, isSenderVerified: $0, subject: "Receipt"
            )
        }
        library.record(mail: mail, from: source, today: today)
        #expect(library.plans.map(\.name) == ["Netflix"])
        // A later check may only come across the copy.
        library.record(mail: mail.filter { $0.isSenderVerified == false }, from: source, today: today)
        #expect(library.plans.map(\.name) == ["Netflix"])
        library.file(mail: mail, from: source, isWhole: true)
        #expect(library.sources.first?.mail.map(\.isSenderVerified) == [true])
        // Everything was read again and nobody vouches for it any more.
        library.file(mail: mail.filter { $0.isSenderVerified == false }, from: source, isWhole: true)
        #expect(library.sources.first?.mail.map(\.isSenderVerified) == [false])
    }

    /// These names can be sent to Claude, so none may come from an email.
    @Test func onlyBankNamesAreLookedUp() {
        var (library, source) = library(monthly(5, ending: Day(2026, 5, 28), "42.00", "HARLOW AND FINCH"))
        let mail = [Day(2026, 5, 2), Day(2026, 6, 2)].map { day in
            BillingEvent(
                id: "mail-\(day.number)", day: day, kind: .charge, merchant: "Dear Sam your card 4242", amount: 9, currency: "USD",
                cadence: .monthly, provesRecurring: true, isSenderVerified: true, subject: "Receipt"
            )
        }
        library.record(mail: mail, from: source, today: today)
        #expect(library.questions(on: today).count == 2)
        #expect(library.unknownMerchants(on: today).map { $0.name.lowercased() } == ["harlow and finch"])
    }

    @Test func aHandTypedPlanIsNotDoubledWhenTheBankConfirmsIt() throws {
        var (library, source) = library([])
        library.add(Plan(name: "Netflix", amount: 17, currency: "USD", cadence: .monthly, nextDay: Day(2026, 7, 3), category: "Streaming", added: today))
        library.record(charges: monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"), from: source, today: today)
        #expect(library.plans.count == 1)
        #expect(library.plans.first?.isManual == false)
    }

    /// Nobody said it was monthly or in dollars, so a yearly charge must not show as twelve of them.
    @Test func whatWasLeftOpenComesFromTheCharge() throws {
        var (library, source) = library([])
        let device = Locale.current.currency?.identifier ?? "USD"
        library.add(picked: [Plan(name: "Amazon Prime", amount: nil, currency: device, cadence: nil, nextDay: nil, added: today)], today: today)
        #expect(library.plans.first?.currency == device)
        let line = Charge(id: "prime", day: Day(2026, 3, 2), amount: 139, currency: device == "EUR" ? "USD" : "EUR", descriptor: "AMAZON PRIME*2K8XY1AB3", account: "card")
        library.record(charges: [line], from: source, today: today)
        let plan = try #require(library.plans.first)
        #expect(library.plans.count == 1)
        #expect(plan.amount == 139)
        #expect(plan.cadence == .annual)
        #expect(plan.currency == line.currency)
    }

    /// A second copy would count twice.
    @Test func pickingWhatIsHereAlreadyBringsItBack() throws {
        var (ended, _) = library(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"))
        ended.update(try #require(ended.plans.first).id) { $0.end(on: Day(2026, 6, 10)) }
        #expect(ended.plans.first?.isCurrent(on: today) == false)
        ended.add(picked: [pick("Netflix")], today: today)
        #expect(ended.plans.count == 1)
        #expect(ended.plans.first?.isRunning(on: today) == true)

        var (refused, _) = library(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"))
        refused.remove(try #require(refused.plans.first).id)
        refused.add(picked: [pick("netflix", "20")], today: today)
        #expect(refused.plans.count == 1)
        #expect(refused.plans.first?.isRunning(on: today) == true)
        #expect(refused.plans.first?.amount == 20)

        var (asked, _) = library(monthly(5, ending: Day(2026, 5, 28), "42.00", "HARLOW AND FINCH"))
        let question = try #require(asked.questions(on: today).first)
        asked.add(picked: [pick(question.name.lowercased())], today: today)
        #expect(asked.plans.map(\.id) == [question.id])
        #expect(asked.questions(on: today).isEmpty)
        // A name of its own is another one.
        asked.add(picked: [pick("Sam's Netflix")], today: today)
        #expect(asked.plans.count == 2)
    }

    /// Named first and found on a statement later: each row is what the person picked, what the
    /// bank shows, and the list that should come out.
    @Test(arguments: picked)
    func aPickOnlyJoinsItsOwnCharges(picked: Case) {
        var (library, source) = library([])
        library.add(picked: picked.picks, today: today)
        library.record(charges: picked.charges, from: source, today: today)
        #expect(library.plans.map { "\($0.name) \($0.amount.map { "\($0)" } ?? "-")" }.sorted() == picked.list)
    }

    struct Case: Sendable {
        let picks: [Plan], charges: [Charge], list: [String]
    }

    private static let picked: [Case] = [
        // A kind of business is many companies.
        Case(picks: [pick("Geico")], charges: monthly(4, ending: Day(2026, 6, 3), "61.20", "TRUPANION PET"), list: ["Geico -", "Trupanion Pet 61.2"]),
        Case(picks: [pick("Geico")], charges: monthly(4, ending: Day(2026, 6, 3), "120", "GEICO *AUTO"), list: ["Geico 120"]),
        Case(picks: [pick("Insurance")], charges: monthly(4, ending: Day(2026, 6, 3), "120", "GEICO *AUTO"), list: ["Insurance 120"]),
        Case(picks: [pick("Car insurance"), pick("Pet insurance")], charges: monthly(4, ending: Day(2026, 6, 3), "120", "GEICO *AUTO"), list: ["Car insurance -", "Geico Auto 120", "Pet insurance -"]),
        // The bank's own spelling of a company.
        Case(picks: [pick("SoCalGas", "45")], charges: monthly(5, ending: Day(2026, 6, 3), "46.10", "SO CAL GAS PAID SCGC"), list: ["SoCalGas 45"]),
        Case(picks: [pick("Con Edison", "90")], charges: monthly(5, ending: Day(2026, 6, 3), "92", "CON ED OF NY INTELL CK"), list: ["Con Edison 90"]),
        Case(picks: [pick("Duke Energy bill", "120")], charges: monthly(5, ending: Day(2026, 6, 3), "121", "DUKEENERGY BILL PAY"), list: ["Duke Energy bill 120"]),
        Case(picks: [pick("Waste Management", "40")], charges: monthly(5, ending: Day(2026, 6, 3), "40", "WM.COM"), list: ["Waste Management 40"]),
        Case(picks: [pick("Bright Horizons", "900")], charges: monthly(5, ending: Day(2026, 6, 3), "900", "BRIGHTHORIZONS CHILDCARE"), list: ["Bright Horizons 900"]),
        Case(picks: [pick("Toyota Financial Services", "410")], charges: monthly(5, ending: Day(2026, 6, 3), "410", "TOYOTA FINANCIAL PMT"), list: ["Toyota Financial Services 410"]),
        Case(picks: [pick("Nelnet student loans", "100")], charges: monthly(5, ending: Day(2026, 6, 3), "101", "NELNET STUDENT LN"), list: ["Nelnet student loans 100"]),
        Case(picks: [pick("Blue Cross Blue Shield", "300")], charges: monthly(5, ending: Day(2026, 6, 3), "300", "BLUE CROSS CA"), list: ["Blue Cross Blue Shield 300"]),
        Case(picks: [pick("Bright Horizons Emma", "900")], charges: monthly(5, ending: Day(2026, 6, 3), "900", "BRIGHTHORIZONS CHILDCARE"), list: ["Bright Horizons Emma 900"]),
        Case(picks: [pick("Mercury Insurance Group", "100")], charges: monthly(5, ending: Day(2026, 6, 3), "101", "MERCURY INSURANCE"), list: ["Mercury Insurance Group 100"]),
        Case(picks: [pick("Geico", "61")], charges: monthly(5, ending: Day(2026, 6, 3), "61.20", "TRUPANION PET"), list: ["Geico 61", "Trupanion Pet 61.2"]),
        // Two things from one company.
        Case(picks: [pick("Adobe Stock", "29.99"), pick("Adobe")], charges: monthly(4, ending: Day(2026, 6, 3), "29.99", "ADOBE INC"), list: ["Adobe -", "Adobe Stock 29.99"]),
        Case(picks: [pick("Adobe Stock", "29.99"), pick("Adobe")], charges: monthly(4, ending: Day(2026, 6, 3), "59.99", "ADOBE INC"), list: ["Adobe 59.99", "Adobe Stock 29.99"]),
        Case(picks: [pick("HEY"), pick("Basecamp")], charges: monthly(4, ending: Day(2026, 6, 3), "15", "BASECAMP"), list: ["Basecamp 15", "HEY -"]),
        // Another name for the same, and a price from memory.
        Case(picks: [pick("NYT")], charges: monthly(4, ending: Day(2026, 6, 3), "17", "NYTIMES*NYTIMES"), list: ["NYT 17"]),
        Case(picks: [pick("Netflix", "15.49")], charges: monthly(4, ending: Day(2026, 6, 3), "19.43", "NETFLIX.COM"), list: ["Netflix 15.49"]),
        Case(picks: [pick("Netflix", "10", currency: "EUR")], charges: monthly(4, ending: Day(2026, 6, 3), "20", "NETFLIX.COM"), list: ["Netflix 10", "Netflix 20"]),
        // The ring is not the membership, and any shop can be called Bolt.
        Case(picks: [pick("Oura")], charges: [charge(Day(2026, 5, 3), "349", "OURARING.COM")], list: ["Oura -", "Oura 349"]),
        Case(picks: [pick("Bolt")], charges: monthly(5, ending: Day(2026, 6, 3), "9.10", "BOLT.EU"), list: ["Bolt -", "Bolt 9.1"]),
    ]

    @Test func twoBillsFromOneCompanyGoByTheirPrices() {
        var (library, source) = library([])
        library.add(picked: [pick("State Farm home", "100"), pick("State Farm Honda", "110")], today: today)
        library.record(charges: monthly(5, ending: Day(2026, 6, 3), "110", "STATE FARM INSURANCE") + monthly(5, ending: Day(2026, 6, 20), "101", "STATE FARM RO 27"), from: source, today: today)
        #expect(library.plans.map { "\($0.name) \($0.detection.map { "\($0.amount)" } ?? "-")" }.sorted() == ["State Farm Honda 110", "State Farm home 101"])
    }

    /// By price alone, the cabin's bill goes to the house and the other one is listed twice.
    @Test func twoBillsWithNamesOfTheirOwnGoByThoseFirst() {
        var (library, source) = library([])
        library.add(picked: [pick("SoCalGas cabin", "100"), pick("SoCalGas home", "112")], today: today)
        library.record(charges: monthly(5, ending: Day(2026, 6, 3), "90", "SOCALGAS CABIN") + monthly(5, ending: Day(2026, 6, 20), "101", "SOCALGAS HOME"), from: source, today: today)
        #expect(library.plans.map { "\($0.name) \($0.detection.map { "\($0.amount)" } ?? "-")" }.sorted() == ["SoCalGas cabin 90", "SoCalGas home 101"])
    }

    /// The person has it now, whatever an old statement says. What runs is what they mean, also when it turns up last.
    @Test func anOldHistoryDoesNotEndAPick() throws {
        var (library, source) = library([])
        library.add(picked: [pick("Strava")], today: today)
        let recent = charge(Day(2026, 5, 30), "31.07", "TRADER JOE'S")
        library.record(charges: monthly(6, ending: Day(2025, 3, 3), "11.99", "STRAVA") + [recent], from: source, today: today)
        let id = try #require(library.plans.first).id
        #expect(library.plans.count == 1)
        #expect(library.plans.first?.isRunning(on: today) == true)
        #expect(library.plans.first?.nextDay(on: today) == nil)

        library.record(charges: [charge(Day(2025, 6, 1), "79.99", "STRAVA"), charge(Day(2026, 6, 1), "79.99", "STRAVA")], from: source, today: today)
        let strava = try #require(library.plans.first { $0.id == id })
        #expect(strava.amount == Decimal(string: "79.99"))
        #expect(strava.nextDay(on: today) == Day(2027, 6, 1))
        #expect(library.plans.filter { $0.isRunning(on: today) }.count == 1)
    }

    /// Having said so once doesn't keep it alive for good.
    @Test func aPickThatStopsChargingEnds() {
        var (library, source) = library([])
        library.add(picked: [pick("Netflix")], today: today)
        library.record(charges: monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"), from: source, today: today)
        #expect(library.plans.map { $0.isRunning(on: today) } == [true])
        library.record(charges: [charge(Day(2026, 8, 30), "31.07", "TRADER JOE'S")], from: source, today: Day(2026, 9, 1))
        #expect(library.plans.map { $0.status(on: Day(2026, 9, 1)) } == [.ended])
    }

    /// The price they remember is what an old one cost, but they still have the one that runs.
    @Test func aPickAtAnOldPriceIsTheOneThatRuns() {
        var (library, _) = library(monthly(4, ending: Day(2026, 6, 3), "19.43", "NETFLIX.COM"))
        var old = pick("Netflix", "15.49")
        old.end(on: Day(2025, 6, 3))
        library.add(old)
        library.add(picked: [pick("Netflix", "15.49")], today: today)
        #expect(library.plans.map { $0.isRunning(on: today) } == [true, false])
    }

    /// Two picks at once are two subscriptions, even when their names overlap.
    @Test func picksOfOneBatchStayApart() {
        var (library, _) = library([])
        library.add(picked: [pick("Adobe Stock", "29.99"), pick("Adobe", "29.99")], today: today)
        #expect(library.plans.map(\.name) == ["Adobe Stock", "Adobe"])
        // Also one after the other.
        library.add(picked: [pick("Adobe Express", "29.99")], today: today)
        library.add(picked: [pick("SoCalGas home", "45")], today: today)
        library.add(picked: [pick("SoCalGas cabin", "45")], today: today)
        #expect(library.plans.count == 5)
        library.add(picked: [pick("adobe", "31.99")], today: today)
        #expect(library.plans.count == 5)
    }

    @Test(arguments: [("17.99", "19.99"), ("19.43", "21.59")])
    func aTypedPriceStaysUntilTheNewOneIsCharged(old: String, new: String) throws {
        var (library, source) = library(monthly(4, ending: Day(2026, 6, 3), old, "NETFLIX.COM"))
        let plan = try #require(library.plans.first)
        library.update(plan.id) { ($0.edits.amount, $0.edits.amountSetOn) = (9, today) }
        let notice = BillingEvent(
            id: "notice", day: Day(2026, 6, 20), kind: .priceChange, merchant: "Netflix", serviceID: "netflix", amount: Decimal(string: "19.99"), oldAmount: Decimal(string: "17.99"),
            currency: "USD", effectiveDay: Day(2026, 8, 3), provesRecurring: true, isSenderVerified: true, subject: "Price update"
        )
        library.record(mail: [notice], from: source, today: Day(2026, 6, 21))
        #expect(library.plans.first?.detection?.priceChange != nil)
        #expect(library.plans.first?.amount == 9)
        library.record(charges: [charge(Day(2026, 7, 3), old, "NETFLIX.COM"), charge(Day(2026, 8, 3), new, "NETFLIX.COM")], from: source, today: Day(2026, 8, 4))
        #expect(library.plans.first?.amount == Decimal(string: new))
    }

    /// People open the app on days when no bank or mailbox is refreshed.
    @Test func datesStayRightWithoutNewData() throws {
        let (netflix, _) = library(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"))
        var plan = try #require(netflix.plans.first)
        plan.detection?.status = .ending
        #expect(plan.status(on: Day(2026, 7, 3)) == .ending)
        #expect(plan.status(on: Day(2026, 7, 4)) == .ended)
        plan.detection?.status = .trial
        #expect(plan.status(on: Day(2026, 7, 4)) == .active)
        // A trial that was extended is still one until the new date.
        plan.edits.nextDay = Day(2026, 7, 10)
        #expect(plan.status(on: Day(2026, 7, 10)) == .trial)
        #expect(plan.status(on: Day(2026, 7, 11)) == .active)

        var monthEnd = Library()
        monthEnd.add(Plan(name: "Rent", amount: 900, currency: "USD", cadence: .monthly, nextDay: Day(2026, 1, 31), category: "Home", added: today))
        let due = monthEnd.due(from: Day(2026, 2, 1), through: Day(2026, 4, 30), today: Day(2026, 2, 1))
        #expect(due.map(\.day) == [Day(2026, 2, 28), Day(2026, 3, 31), Day(2026, 4, 30)])
    }

    /// The person knows better than Tally whether a plan goes on.
    @Test func thePersonDecidesWhetherAPlanEnded() throws {
        let monthEnds = [Day(2025, 11, 30), Day(2025, 12, 31), Day(2026, 1, 31), Day(2026, 2, 28)].map { charge($0, "17.99", "NETFLIX.COM") }
        var (library, _) = library(monthly(5, ending: Day(2026, 5, 28), "42.00", "HARLOW AND FINCH") + monthEnds)
        let question = try #require(library.questions(on: today).first)
        library.update(question.id) { $0.end(on: Day(2026, 6, 1)) }
        #expect(library.plans.first { $0.id == question.id }?.isListed == true)

        let netflix = try #require(library.plans.first { $0.name == "Netflix" })
        #expect(netflix.status(on: today) == .ended)
        library.update(netflix.id) { $0.resume() }
        let resumed = try #require(library.plans.first { $0.id == netflix.id })
        #expect(resumed.status(on: today) == .active)
        #expect(resumed.nextDay(on: today) == Day(2026, 6, 30))
    }

    @Test func anExtendedTrialLastsUntilItIsPaidFor() throws {
        var (library, source) = library([])
        let mail = BillingEvent(
            id: "trial", day: Day(2026, 5, 27), kind: .trial, merchant: "Netflix", serviceID: "netflix", amount: Decimal(string: "17.99"),
            currency: "USD", cadence: .monthly, effectiveDay: Day(2026, 6, 10), provesRecurring: true, isSenderVerified: true, subject: "Your trial"
        )
        library.record(mail: [mail], from: source, today: Day(2026, 6, 5))
        let trial = try #require(library.plans.first)
        library.update(trial.id) { $0.edits.nextDay = Day(2026, 6, 20) }
        for day in [Day(2026, 6, 12), Day(2026, 6, 13)] {
            library.refresh(today: day)
            #expect(library.plans.map { $0.status(on: day) } == [.trial])
            #expect(library.plans.map { $0.nextDay(on: day) } == [Day(2026, 6, 20)])
        }
        #expect(library.plans.map { $0.status(on: Day(2026, 6, 21)) } == [.active])
        library.record(charges: [charge(Day(2026, 6, 14), "17.99", "NETFLIX.COM")], from: source, today: Day(2026, 6, 15))
        #expect(library.plans.map { $0.status(on: Day(2026, 6, 15)) } == [.active])
    }

    @Test func anOldDateDoesNotHideANewTrial() throws {
        var (library, _) = library(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"))
        let id = try #require(library.plans.first?.id)
        library.update(id) {
            $0.edits.nextDay = Day(2026, 1, 15)
            $0.detection?.status = .trial
            $0.detection?.nextDay = Day(2026, 7, 1)
        }
        #expect(library.plans.map { $0.status(on: Day(2026, 6, 20)) } == [.trial])
        #expect(library.plans.map { $0.nextDay(on: Day(2026, 6, 20)) } == [Day(2026, 7, 1)])
    }

    @Test func warnsWhenACancelledPlanChargesAgain() throws {
        var (library, source) = library(monthly(4, ending: Day(2026, 5, 3), "17.99", "NETFLIX.COM"))
        let id = try #require(library.plans.first?.id)
        library.update(id) { $0.edits.endedOn = Day(2026, 5, 10) }
        #expect(library.plans.first?.status(on: today) == .ended)
        #expect(library.notices(on: today).isEmpty)

        library.record(charges: [charge(Day(2026, 6, 3), "17.99", "NETFLIX.COM")], from: source, today: today)
        let notice = try #require(library.notices(on: today).first)
        #expect(notice.kind == .chargedAfterCancelling)
        library.hiddenNotices.insert(notice.id)
        #expect(library.notices(on: today).isEmpty)
    }

    /// "It stops Jun 3" means the charge due that day shouldn't come. One from before
    /// they said so was fair, even if the bank shows it later.
    @Test(arguments: [(Day(2026, 5, 20), true), (Day(2026, 6, 2), true), (Day(2026, 6, 3), false)])
    func warnsWhenTheChargeAPlanWasToStopBeforeStillComes(said: Day, warns: Bool) throws {
        var (library, source) = library(monthly(4, ending: Day(2026, 5, 3), "17.99", "NETFLIX.COM"))
        let id = try #require(library.plans.first?.id)
        // Even when the bank's file and the person name different currencies.
        library.update(id) {
            $0.edits.currency = "CAD"
            $0.end(on: Day(2026, 6, 3), insteadOfChargeAsOf: said)
        }
        #expect(library.notices(on: today).isEmpty)

        library.record(charges: [charge(Day(2026, 6, 3), "17.99", "NETFLIX.COM")], from: source, today: today)
        #expect(library.notices(on: today).map(\.kind) == (warns ? [.chargedAfterCancelling] : []))
    }

    /// A charge can come a day early, just before they cancel.
    @Test func aChargeOnTheDayTheyCancelledWasFair() throws {
        var (library, source) = library(monthly(4, ending: Day(2026, 5, 3), "17.99", "NETFLIX.COM"))
        let id = try #require(library.plans.first?.id)
        library.update(id) { $0.end(on: Day(2026, 6, 3), insteadOfChargeAsOf: Day(2026, 6, 2)) }
        library.record(charges: [charge(Day(2026, 6, 2), "17.99", "NETFLIX.COM")], from: source, today: today)
        #expect(library.notices(on: today).isEmpty)
    }

    @Test func savingKeepsEverythingAndSurvivesADamagedFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = LibraryFile(url: folder.appending(path: "library.json"))
        #expect(try file.load() == nil)

        let sample = Library.sample(today: today)
        try file.save(sample)
        #expect(try file.load()?.library == sample)
        try file.save(sample)
        try Data("{\"version\": 1, half a fi".utf8).write(to: file.url)
        let restored = try #require(try file.load())
        #expect(restored.library == sample)
        #expect(restored.isFromBackup)

        try Data("{\"version\": 99}".utf8).write(to: file.url)
        #expect(throws: LibraryFile.Failure.self) { try file.load() }
        #expect(FileManager.default.fileExists(atPath: file.url.path))

        // Erasing leaves nothing behind, not even the damaged copy set aside above.
        try file.erase()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    /// Adding it twice would count its price twice.
    @Test func somethingLeftOutIsAddedOnce() throws {
        var library = Library.sample(today: today)
        let item = try #require(library.leftOut.first)
        let id = library.keep(item, today: today)
        let added = try #require(library.plans.last)
        #expect(added.id == id)
        #expect(added.name == item.name)
        library.update(added.id) { $0.edits.name = "Groceries" }
        #expect(library.leftOut.contains(item) == false)
        let count = library.plans.count
        library.keep(item, today: today)
        #expect(library.plans.count == count)
    }

    /// Undo can come long after the removal, with new charges and edits in between.
    @Test func takingBackARemovalLosesNothingThatCameSince() throws {
        var (library, source) = library(monthly(4, ending: Day(2026, 5, 20), "17.99", "NETFLIX.COM"))
        library.update(library.plans[0].id) { $0.edits.notes = "Shared with Sam" }
        let netflix = library.plans[0]
        let spotify = Plan(name: "Spotify", amount: 12.99, currency: "USD", cadence: .monthly, nextDay: Day(2026, 6, 20), category: "Music", added: today)
        library.add(spotify)
        library.remove(netflix.id)
        library.remove(spotify.id)
        library.record(charges: [charge(Day(2026, 6, 20), "19.99", "NETFLIX.COM")] + monthly(4, ending: Day(2026, 6, 20), "12.99", "SPOTIFY USA"), from: source, today: Day(2026, 6, 30))

        library.restore(netflix)
        library.restore(spotify)
        #expect(library.plans.count == 2)
        #expect(library.plans.first { $0.id == spotify.id }?.detection != nil)
        let back = try #require(library.plans.first { $0.id == netflix.id })
        #expect(back.isListed && back.edits.notes == "Shared with Sam" && back.amount == Decimal(string: "19.99"))

        library.update(netflix.id) { $0.edits.notes = "Not shared any more" }
        library.restore(netflix)
        #expect(library.plans.first { $0.id == netflix.id }?.edits.notes == "Not shared any more")
    }

    /// Google cancels every key an account gave Tally, so a sign-in that stops halfway
    /// must not take a connected account down with it.
    @Test func aStoppedSignInLeavesConnectedAccountsAlone() {
        var library = Library()
        library.add(Source(kind: .mail(host: "imap.example.com", address: "sam@example.com"), name: "Mail", added: today))
        #expect(library.mayCancelGoogleKey(for: "sam@example.com") && library.mayCancelGoogleKey(for: nil))

        for address in ["sam@example.com", "kim@example.com"] { library.add(Source(kind: .google(address: address), name: address, added: today)) }
        #expect(library.mayCancelGoogleKey(for: "sam@example.com") == false && library.mayCancelGoogleKey(for: "kim@example.com") == false)
        #expect(library.mayCancelGoogleKey(for: nil) == false)
        #expect(library.mayCancelGoogleKey(for: "lee@example.com"))
    }

    /// The sample is the first thing many people see, so it has to show the
    /// app at its best.
    @Test(arguments: [Day(2026, 6, 15), Day(2026, 12, 31), Day(2027, 3, 1)])
    func theSampleShowsEveryKindOfFinding(day: Day) {
        let library = Library.sample(today: day)
        let kinds = Set(library.notices(on: day).map(\.kind))
        #expect(kinds.isSuperset(of: [.trialEnding, .priceRise, .yearlyRenewal]))
        #expect(library.questions(on: day).count == 1)
        #expect(library.monthlyTotals(bills: true, on: day)["USD"] ?? 0 > 0)
        #expect(library.plans.contains { $0.status(on: day) == .ended })
        #expect(library.plans.contains { $0.name.hasPrefix("iCloud") })
    }
}
