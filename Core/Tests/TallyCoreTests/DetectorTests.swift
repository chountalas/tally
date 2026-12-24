import Foundation
import Testing
@testable import TallyCore

struct DetectorTests {
    @Test func addsAKnownServiceWithItsNextBillingDay() throws {
        let found = detect(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM 866-579-7172 CA")).detections
        let netflix = try #require(found.first)
        #expect(found.count == 1)
        #expect(netflix.verdict == .subscription)
        #expect(netflix.status == .active)
        #expect(netflix.cadence == .monthly)
        #expect(netflix.nextDay == Day(2026, 7, 3))
    }

    @Test func habitsAreNotSubscriptions() {
        let coffee = (0..<12).map { charge(today.adding(days: -$0 * 7), "5.75", "STARBUCKS STORE 04512") }
        let groceries = monthly(5, ending: Day(2026, 6, 1), "84.20", "WHOLE FOODS MKT 10234")
        #expect(detect(coffee + groceries).detections.isEmpty)
    }

    /// Rent to a landlord repeats as perfectly as any subscription.
    @Test func neverAddsAnUnknownBusinessWithoutAsking() {
        let found = detect(monthly(8, ending: Day(2026, 6, 1), "42.00", "HARLOW AND FINCH")).detections
        #expect(found.allSatisfy { $0.verdict == .unsure })
    }

    @Test func householdBillsAreListedApart() {
        let found = detect(monthly(4, ending: Day(2026, 6, 5), "79.99", "COMCAST CABLE COMM")).detections
        #expect(found.map(\.verdict) == [.bill])
    }

    @Test func reportsAPriceRise() throws {
        let old = monthly(3, ending: Day(2026, 4, 9), "11.99", "SPOTIFY USA")
        let new = monthly(2, ending: Day(2026, 6, 9), "13.99", "SPOTIFY USA")
        let spotify = try #require(detect(old + new).detections.first)
        #expect(spotify.amount == Decimal(string: "13.99"))
        #expect(spotify.priceChange?.old == Decimal(string: "11.99"))
        #expect(spotify.chargeIDs.count == 5)
    }

    @Test func twoPlansFromOneCompanyStaySeparate() {
        let personal = monthly(4, ending: Day(2026, 6, 2), "20.00", "CLAUDE.AI SUBSCRIPTION")
        let work = monthly(4, ending: Day(2026, 6, 13), "100.00", "CLAUDE.AI SUBSCRIPTION")
        let found = detect(personal + work).detections
        #expect(found.map(\.amount).sorted() == [20, 100])
        #expect(Set(found.map(\.id)).count == 2)
    }

    @Test func aStoppedSubscriptionIsMarkedEnded() {
        let found = detect(monthly(5, ending: Day(2026, 2, 10), "17.99", "HULU 877-8244858 CA")).detections
        #expect(found.map(\.status) == [.ended])
    }

    /// An old file is not evidence that everything was cancelled.
    @Test func silenceAfterTheHistoryEndsProvesNothing() {
        let charges = monthly(4, ending: Day(2026, 3, 10), "17.99", "HULU 877-8244858 CA")
        let found = Detector().detect(charges: charges, today: today).detections
        #expect(found.map(\.status) == [.active])
    }

    @Test func aReceiptNamesAnAppleCharge() throws {
        let receipt = events(email(from: "no_reply@email.apple.com", "Your receipt from Apple.", on: Day(2026, 6, 4), [
            "Receipt", "June 4, 2026", "Order ID:", "M1ABCDEFGH", "Apple Account:", "someone@example.com",
            "Halide Mark II - Pro Camera", "Halide Membership (Annual)", "Renews June 4, 2027", "$19.99", "Billing and Payment", "$19.99"
        ]))
        let found = detect([charge(Day(2026, 6, 5), "19.99", "APPLE.COM/BILL 866-712-7753 CA")], emails: receipt).detections
        let app = try #require(found.first)
        #expect(app.name.hasPrefix("Halide"))
        #expect(app.cadence == .annual)
        #expect(app.nextDay == Day(2027, 6, 4))
        #expect(app.chargeIDs.count == 1)
    }

    @Test func oneReceiptNamesTheWholeRunOfAppleCharges() {
        let receipt = events(email(from: "no_reply@email.apple.com", "Your receipt from Apple.", on: Day(2026, 6, 4), [
            "Receipt", "Halide Mark II - Pro Camera", "Halide Membership (Monthly)", "Renews July 4, 2026", "$2.99"
        ]))
        let halide = monthly(6, ending: Day(2026, 6, 4), "2.99", "APPLE.COM/BILL 866-712-7753 CA")
        let other = monthly(6, ending: Day(2026, 6, 19), "2.99", "APPLE.COM/BILL 866-712-7753 CA").filter { $0.day < today }
        let found = detect(halide + other, emails: receipt).detections
        #expect(found.first { $0.name.hasPrefix("Halide") }?.chargeIDs.count == 6)
        #expect(found.first { $0.name.hasPrefix("Apple") }?.chargeIDs.count == 5)
    }

    @Test func aCancellationEmailEndsThePlanAtItsLastDay() throws {
        let canceled = events(email(from: "info@account.netflix.com", name: "Netflix", "Your membership has been canceled", on: Day(2026, 6, 10), [
            "We've canceled your membership.", "You have access until July 3, 2026."
        ]))
        let netflix = try #require(detect(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"), emails: canceled).detections.first)
        #expect(netflix.status == .ending)
        #expect(netflix.nextDay == Day(2026, 7, 3))
    }

    /// Without this the last day slides forward with every scan of an old file.
    @Test func aCancelledPlansLastDayStaysPut() {
        let charges = monthly(4, ending: Day(2026, 3, 10), "17.99", "HULU 877-8244858 CA")
        let canceled = events(email(from: "no-reply@hulumail.com", name: "Hulu", "Your subscription has been canceled", on: Day(2026, 3, 20), ["We've canceled your subscription."]))
        #expect(canceled.count == 1)
        let status = { (today: Day) in Detector().detect(charges: charges, emails: canceled, today: today).detections.map(\.status) }
        #expect(status(Day(2026, 4, 1)) == [.ending])
        #expect(status(Day(2026, 6, 15)) == [.ended])

        // Billed on the last of the month, so February's charge doesn't cut March short.
        let monthEnds = [Day(2025, 11, 30), Day(2025, 12, 31), Day(2026, 1, 31), Day(2026, 2, 28)].map { charge($0, "17.99", "HULU 877-8244858 CA") }
        let march = events(email(from: "no-reply@hulumail.com", name: "Hulu", "Your subscription has been canceled", on: Day(2026, 3, 1), ["We've canceled your subscription."]))
        #expect(Detector().detect(charges: monthEnds, emails: march, today: Day(2026, 3, 29)).detections.map(\.nextDay) == [Day(2026, 3, 31)])
    }

    @Test func aCancellationNeverGuessesBetweenCurrencies() {
        let home = monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM")
        let away = home.map { Charge(id: $0.id + "-cad", day: $0.day, amount: 20, currency: "CAD", descriptor: $0.descriptor, account: "away") }
        let canceled = events(email(from: "info@account.netflix.com", name: "Netflix", "Your membership has been canceled", on: Day(2026, 6, 10), ["We've canceled your membership."]))
        #expect(canceled.count == 1)
        #expect(detect(home + away, emails: canceled).detections.map(\.status) == [.active, .active])
    }

    @Test func aTrialNobodyPaidForIsNoSubscription() {
        let mail = { (subject: String, day: Day, line: String) in events(email(from: "no-reply@dropbox.com", name: "Dropbox", subject, on: day, [line])) }
        let start = mail("Your free trial has started", Day(2026, 5, 10), "Your Dropbox trial ends on June 9, 2026. Then $11.99/month.")
        let end = mail("Your trial has ended", Day(2026, 6, 9), "Upgrade for $11.99/month to keep your extra space.")
        #expect(start.map(\.kind) + end.map(\.kind) == [.trial, .trialEnded])
        #expect(detect([], emails: end).detections.isEmpty)
        #expect(detect([], emails: start + end).detections.map(\.status) == [.ended])
        let unpriced = mail("Your free trial has started", Day(2026, 5, 10), "Your Dropbox trial ends on June 9, 2026.")
        #expect(detect([], emails: unpriced + end).detections.map(\.status) == [.ended])
        #expect(detect([charge(Day(2026, 6, 9), "11.99", "DROPBOX*XK29 DROPBOX.COM")], emails: start + end).detections.map(\.status) == [.active])
        // Sounds paid, but only a charge or a receipt would prove it.
        let paid = mail("Your trial has ended", Day(2026, 6, 9), "Your Dropbox subscription has started at $11.99/month.")
        #expect(detect([], emails: paid).detections.map(\.verdict) == [.unsure])
    }

    @Test func aBiggerPlansTrialLeavesAPaidPlanAlone() {
        let yearly = [charge(Day(2026, 1, 20), "119.88", "DROPBOX*2K4 DROPBOX.COM CA")]
        let mail = { (subject: String, day: Day, line: String) in events(email(from: "no-reply@dropbox.com", name: "Dropbox", subject, on: day, [line])) }
        // The paid plan had a trial of its own once, over before the other began.
        let own = mail("Your free trial ends in 3 days", Day(2026, 1, 17), "Your Dropbox trial ends on January 20, 2026. Then $119.88/year.")
        #expect(own.map(\.kind) == [.trial])
        for (subject, line) in [
            ("Your Dropbox Professional trial has started", "Your trial ends on July 10, 2026. Then $19.99/month."),
            ("Your Dropbox Professional trial has ended", "Upgrade for $19.99/month."),
            ("Your Dropbox Professional trial has been canceled", "You won't be charged. Your Dropbox Plus plan stays the same.")
        ] {
            let trial = mail(subject, Day(2026, 6, 10), line)
            #expect(trial.count == 1)
            #expect(detect(yearly, emails: own + trial).detections.map(\.status) == [.active])
            let found = detect(yearly, emails: trial).detections
            #expect(found.map(\.status) == [.active])
            #expect(found.map(\.cadence) == [.annual])
            #expect(found.map(\.nextDay) == [Day(2027, 1, 20)])
        }
    }

    @Test(arguments: [("1.00", 5), ("4.99", 5), ("4.99", 7)]) func cancellingATrialThatCostALittleEndsIt(price: String, posted: Int) {
        let mail = { (subject: String, day: Day, line: String) in events(email(from: "no-reply@dropbox.com", name: "Dropbox", subject, on: day, [line])) }
        let start = mail("Your free trial has started", Day(2026, 6, 5), "Your Dropbox trial ends on July 5, 2026. Then $11.99/month.")
        let canceled = mail("Your free trial has been canceled", Day(2026, 6, 10), "We've canceled your Dropbox trial.")
        #expect(start.map(\.kind) + canceled.map(\.kind) == [.trial, .canceled])
        #expect(detect([charge(Day(2026, 6, posted), price, "DROPBOX*2K4 DROPBOX.COM CA")], emails: start + canceled).detections.map(\.status) == [.ending])
    }

    /// The catalog knows the word "yoga", not this studio.
    @Test func aLocalStudiosEmailsJoinItsCharges() {
        let charges = monthly(4, ending: Day(2026, 6, 3), "85.00", "HARLOW YOGA STUDIO")
        let canceled = events(email(from: "hello@harlow.example", name: "Harlow Yoga Studio", "Your membership has been canceled", on: Day(2026, 6, 10), ["We've canceled your membership."]))
        #expect(canceled.count == 1)
        #expect(detect(charges, emails: canceled).detections.map(\.status) == [.ending])
    }

    /// A scam notice must not add a service, or touch a real one.
    @Test func aFakeNoticeChangesNothing() throws {
        let fake = events(email(from: "billing@renewals.example", name: "Netflix", "Your Netflix membership has been canceled", on: Day(2026, 6, 10), [
            "Your Netflix subscription has been cancelled. Your new price is $399.99 per month."
        ]))
        #expect(fake.count == 1)
        #expect(detect([], emails: fake).detections.isEmpty)
        let netflix = try #require(detect(monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM"), emails: fake).detections.first)
        #expect(netflix.status == .active)
        #expect(netflix.amount == Decimal(string: "17.99"))
    }

    /// Saved decisions are keyed by id, so older history must not move them.
    @Test func olderHistoryKeepsEachPlansIdentity() {
        let personal = monthly(4, ending: Day(2026, 6, 2), "20.00", "CLAUDE.AI SUBSCRIPTION")
        let work = monthly(4, ending: Day(2026, 6, 13), "100.00", "CLAUDE.AI SUBSCRIPTION")
        let older = charge(Day(2026, 2, 13), "100.00", "CLAUDE.AI SUBSCRIPTION")
        let ids = { (result: DetectionResult) in Dictionary(uniqueKeysWithValues: result.detections.map { ($0.amount, $0.id) }) }
        #expect(ids(detect(personal + work)) == ids(detect(personal + work + [older])))
    }

    @Test func cancellingOnePlanLeavesTheOtherAlone() {
        let personal = monthly(4, ending: Day(2026, 6, 2), "20.00", "CLAUDE.AI SUBSCRIPTION")
        let work = monthly(4, ending: Day(2026, 6, 13), "100.00", "CLAUDE.AI SUBSCRIPTION")
        let canceled = events(email(from: "billing@mail.anthropic.com", name: "Claude", "Your subscription has been canceled", on: Day(2026, 6, 14), [
            "Your Work plan is cancelled.", "You have access until July 13, 2026."
        ]))
        #expect(canceled.count == 1)
        let found = detect(personal + work, emails: canceled).detections
        #expect(found.first { $0.amount == 20 }?.status == .active)
        #expect(found.first { $0.amount == 100 }?.status == .ending)

        // A month later, with no newer bank history, it is over rather than renewed.
        let later = Detector().detect(charges: personal + work, emails: canceled, today: Day(2026, 7, 20)).detections
        #expect(later.first { $0.amount == 100 }?.status == .ended)
        #expect(later.first { $0.amount == 20 }?.status == .active)

        // A yearly plan that lapsed two years ago on the same day has no say.
        let lapsed = (2022...2024).map { charge(Day($0, 7, 13), "200.00", "CLAUDE.AI SUBSCRIPTION") }
        #expect(detect(lapsed + work, emails: canceled).detections.first { $0.amount == 100 }?.status == .ending)
    }

    @Test func yearlyPlansInDifferentMonthsHaveDifferentIdentities() {
        let yearly = { (month: Int) in (2023...2025).map { charge(Day($0, month, 5), "20.00", "CLAUDE.AI SUBSCRIPTION") } }
        let ids = detect(yearly(1) + yearly(10)).detections.map(\.id)
        #expect(ids.count == 2)
        #expect(Set(ids).count == 2)

        // Due on January 31, posted on February 1: still the same plan.
        let onTime = (2023...2025).map { charge(Day($0, 1, 31), "20.00", "CLAUDE.AI SUBSCRIPTION") }
        let late = charge(Day(2026, 2, 1), "20.00", "CLAUDE.AI SUBSCRIPTION")
        #expect(detect(onTime + [late]).detections.map(\.id) == detect(onTime).detections.map(\.id))
    }

    @Test func everyPolicyWithOneInsurerIsListed() {
        let policies = zip([2, 9, 16, 23], ["30.00", "70.00", "120.00", "200.00"]).flatMap { monthly(5, ending: Day(2026, 5, $0), $1, "STATE FARM INSURANCE") }
        #expect(detect(policies).detections.map(\.verdict) == [.bill, .bill, .bill, .bill])
    }

    /// The same basket prices come round every month at a shop used daily.
    @Test func aShopVisitedDailyIsNotManySubscriptions() {
        let visits = (0..<120).map { offset in
            let day = today.adding(days: -offset)
            return charge(day, "\(40 + day.components.day * 3).50", "HARLOW BAIT AND TACKLE")
        }
        #expect(detect(visits).detections.isEmpty)
    }

    // MARK: One payment, seen by the bank and by email

    private func receipts(_ days: [Day], from address: String, _ merchant: String, _ price: String) -> [BillingEvent] {
        days.flatMap { events(email(from: address, name: merchant, "Your receipt from \(merchant)", on: $0, ["Your subscription", "Total", price])) }
    }

    /// The same money must never be listed twice, however differently the bank
    /// and the receipt describe it.
    @Test(arguments: [
        ("CLAUDE.AI SUBSCRIPTION", "28.14", "CAD", "billing@mail.anthropic.com", "Claude", "$20.00", "Claude"),
        ("LANTERNLABS.COM", "24.00", "USD", "billing@lanternlabs.example", "Lantern Labs", "$24.00", "Lantern Labs"),
        ("LANTERNLABS.COM", "25.92", "USD", "billing@lanternlabs.example", "Lantern Labs", "$24.00", "Lantern Labs")
    ])
    func aPaymentIsCountedOnce(line: String, paid: String, currency: String, sender: String, merchant: String, price: String, name: String) {
        let bank = monthly(4, ending: Day(2026, 6, 3), paid, line).map { Charge(id: $0.id, day: $0.day, amount: $0.amount, currency: currency, descriptor: $0.descriptor, account: "card") }
        let found = detect(bank, emails: receipts(bank.suffix(2).map(\.day), from: sender, merchant, price)).detections
        #expect(found.map(\.name) == [name])
        #expect(found.map(\.amount) == [Decimal(string: paid)])
        #expect(found.map(\.status) == [.active])
    }

    /// Known only from email, so the emails have to tell the two cases apart.
    @Test func twoAccountsAtOnePriceAreTwoPlansButAnInvoiceIsNot() {
        let days = [Day(2026, 4, 3), Day(2026, 5, 3), Day(2026, 6, 3)]
        let mine = receipts(days, from: "no-reply@spotify.com", "Spotify", "$11.99")
        let theirs = receipts(days.map { $0.adding(days: 2) }, from: "no-reply@spotify.com", "Spotify", "$11.99")
        let invoices = days.flatMap { events(email(from: "no-reply@spotify.com", name: "Spotify", "Invoice from Spotify", on: $0, ["Your subscription", "Total", "$11.99"])) }
        #expect(detect([], emails: mine + theirs).detections.count == 2)
        #expect(detect([], emails: mine + invoices + mine).detections.count == 1)
    }

    @Test func aReceiptFromAnUnknownSenderJoinsItsCharge() {
        let bank = monthly(5, ending: Day(2026, 6, 3), "24.00", "LANTERNLABS.COM")
        let receipt = receipts([Day(2026, 6, 3)], from: "billing@paddle.example", "Lantern Labs", "$24.00").map { event in
            var event = event
            event.isSenderVerified = false
            return event
        }
        #expect(detect(bank, emails: receipt).detections.map(\.chargeIDs.count) == [5])
    }

    private func appleReceipt(_ day: Day, _ items: [(String, String)]) -> [BillingEvent] {
        let next = day.adding(months: 1).components
        return events(email(from: "no_reply@email.apple.com", "Your receipt from Apple", on: day, items.flatMap { [$0.0, "Pro (Monthly)", "Renews \(next.month)/\(next.day)/\(next.year)", $0.1] }))
    }

    @Test func anAppleReceiptNamesChargesWithTaxOrSeveralApps() {
        let taxed = monthly(4, ending: Day(2026, 6, 5), "10.79", "APPLE.COM/BILL 866-712-7753 CA")
        let halide = detect(taxed, emails: appleReceipt(Day(2026, 6, 4), [("Halide", "$9.99")])).detections
        #expect(halide.map(\.name) == ["Halide"])
        #expect(halide.first?.chargeIDs.count == 4)

        let both = [Day(2026, 5, 4), Day(2026, 6, 4)].flatMap { appleReceipt($0, [("Halide", "$9.99"), ("Paprika", "$4.99")]) }
        let shared = detect(monthly(2, ending: Day(2026, 6, 5), "14.98", "APPLE.COM/BILL 866-712-7753 CA"), emails: both).detections
        #expect(shared.map(\.name).sorted() == ["Halide", "Paprika"])
    }

    /// Two apps that cost the same can't be told apart by price.
    @Test func twoAppsAtOnePriceAreCountedOnceEach() {
        let bank = monthly(3, ending: Day(2026, 6, 5), "9.99", "APPLE.COM/BILL 866-712-7753 CA") + monthly(3, ending: Day(2026, 6, 7), "9.99", "APPLE.COM/BILL 866-712-7753 CA")
        let mail = [4, 5, 6].flatMap { appleReceipt(Day(2026, $0, 5), [("Halide", "$9.99")]) + appleReceipt(Day(2026, $0, 6), [("Paprika", "$9.99")]) }
        let found = detect(bank, emails: mail).detections
        #expect(found.map(\.name).sorted() == ["Halide", "Paprika"])
        #expect(found.map(\.chargeIDs.count) == [3, 3])
        #expect(found.flatMap(\.unbilledIDs) == [])
    }

    @Test func aMicrosoftReceiptFindsItsCrypticCharge() {
        let bank = monthly(6, ending: Day(2026, 6, 5), "9.99", "MSFT * E0600ABCDE MSBILL.INFO WA")
        let mail = [Day(2026, 5, 5), Day(2026, 6, 5)].flatMap { day in
            events(email(from: "microsoft-noreply@microsoft.com", name: "Microsoft", "Your Microsoft 365 subscription receipt", on: day, ["Your subscription", "Total", "$9.99"]))
        }
        let found = detect(bank, emails: mail).detections
        #expect(found.map(\.name) == ["Microsoft 365"])
        #expect(found.map(\.chargeIDs.count) == [6])
    }

    @Test func aPurchaseWithItsOwnReceiptIsNotRenamedAfterItsNeighbour() {
        let plan = monthly(3, ending: Day(2026, 6, 5), "9.99", "MSFT * E0600ABCDE MSBILL.INFO WA")
        let purchase = monthly(3, ending: Day(2026, 6, 6), "9.99", "MSFT * E0700FGHIJ MSBILL.INFO WA")
        let mail = receipts(plan.map(\.day), from: "microsoft-noreply@microsoft.com", "Microsoft 365", "$9.99")
            + receipts(purchase.map(\.day), from: "microsoft-noreply@microsoft.com", "Microsoft", "$9.99")
        let found = detect(plan + purchase, emails: mail).detections.filter { $0.name == "Microsoft 365" }
        #expect(found.map { Set($0.chargeIDs) } == [Set(plan.map(\.id))])
    }

    /// 46 services are named after everyday words.
    @Test func aShopNamedLikeAServiceLeavesItAlone() {
        let make = monthly(5, ending: Day(2026, 6, 3), "10.59", "MAKE.COM PRAHA")
        let shop = events(email(from: "hello@make.example", name: "Make", "Your subscription has been cancelled", on: Day(2026, 6, 6), ["Your subscription has been cancelled."]))
        #expect(detect(make, emails: shop).detections.filter { $0.serviceID == "make" }.map(\.status) == [.active])
    }

    @Test(arguments: ["PANDORA #1234 SEATTLE WA", "SQ *CRAVE TV BAKERS"])
    func aVisitToAShopIsAQuestionAtMost(line: String) {
        #expect(detect([charge(Day(2026, 6, 3), "12.00", line)]).detections.contains { $0.verdict == .subscription } == false)
    }

    @Test func anAppleChargeCannotBorrowAnotherServicesReceipt() {
        let spotify = monthly(4, ending: Day(2026, 6, 3), "11.99", "SPOTIFY USA")
        let apple = monthly(4, ending: Day(2026, 6, 5), "11.99", "APPLE.COM/BILL 866-712-7753 CA")
        let found = detect(spotify + apple, emails: receipts(spotify.map(\.day), from: "no-reply@spotify.com", "Spotify", "$11.99")).detections
        #expect(found.map(\.name).sorted() == ["Apple subscription", "Spotify"])
    }

    /// Prices are public, so knowing one proves nothing.
    @Test func anUnverifiedEmailWithTheRightPriceChangesNothing() {
        let netflix = monthly(4, ending: Day(2026, 6, 3), "17.99", "NETFLIX.COM")
        let fake = events(email(from: "billing@renewals.example", name: "Netflix", "Your Netflix membership has been canceled", on: Day(2026, 6, 6), ["We couldn't renew your membership ($17.99)."]))
        #expect(fake.map(\.isSenderVerified) == [false])
        #expect(detect(netflix, emails: fake).detections.map(\.status) == [.active])
    }

    @Test func aStrangersEmailIsOnlyAQuestion() {
        let stranger = events(email(from: "billing@geekrenewals.example", name: "Geek Renewals", "Your subscription has been renewed", on: Day(2026, 6, 10), ["Amount charged: $399.99", "Your annual subscription has been renewed."]))
        #expect(stranger.map(\.isSenderVerified) == [true])
        #expect(detect([], emails: stranger).detections.map(\.verdict) == [.unsure])
    }

    // MARK: Plans that change

    @Test(arguments: [Day(2026, 2, 3), Day(2026, 2, 14), Day(2026, 6, 3)])
    func movingToYearlyBillingKeepsThePlan(on day: Day) {
        let months = monthly(8, ending: day.adding(months: -1, anchor: 3), "11.99", "STRAVA.COM")
        let found = detect(months + [charge(day, "79.99", "STRAVA.COM")]).detections
        #expect(found.first { $0.status == .active }?.cadence == .annual)
        #expect(found.filter { $0.cadence == .monthly }.map(\.status) == [.ended])
    }

    @Test func aNewPlanIsSeenBesideALongRunningOne() {
        let personal = monthly(24, ending: Day(2026, 6, 2), "20.00", "CLAUDE.AI SUBSCRIPTION")
        let work = monthly(5, ending: Day(2026, 6, 13), "100.00", "CLAUDE.AI SUBSCRIPTION")
        #expect(detect(personal + work).detections.map(\.amount).sorted() == [20, 100])
    }

    @Test(arguments: [1, 5])
    func comingBackAfterAGapIsTheSameSubscription(months: Int) {
        let before = monthly(22, ending: Day(2025, 10, 10), "17.99", "HULU 877-8244858 CA")
        let found = detect(before + monthly(months, ending: Day(2026, 6, 12), "18.99", "HULU 877-8244858 CA")).detections
        #expect(found.map(\.status) == [.active])
        #expect(found.first?.chargeIDs.count == 22 + months)
    }

    @Test func aStandingTransferIsNotASubscription() {
        let saving = monthly(6, ending: Day(2026, 6, 1), "500.00", "RECURRING TRANSFER TO DOE J SAVINGS REF #IB0ABCDEFG")
        #expect(detect(saving).detections.isEmpty)
    }
}
