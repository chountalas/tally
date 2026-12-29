import Foundation
import Testing
@testable import TallyCore

struct BillingEmailTests {
    @Test func readsAStripeReceipt() throws {
        let event = try #require(events(email(from: "invoice+statements@mail.lanternlabs.example", name: "Lantern", "Your receipt from Lantern Labs, Inc. #1111-2222", on: Day(2026, 5, 4), [
            "Receipt from Lantern Labs, Inc.", "$24.00", "Paid May 4, 2026", "Receipt #1111-2222", "May 4–Jun 4, 2026", "Lantern Pro", "Qty 1", "$24.00", "Amount paid", "$24.00"
        ])).first)
        #expect(event.kind == .charge)
        #expect(event.merchant == "Lantern Labs")
        #expect(event.amount == 24)
        #expect(event.cadence == .monthly)
        #expect(event.provesRecurring)
        #expect(event.isSenderVerified)
    }

    /// Fake renewal notices are a common scam.
    @Test(arguments: ["billing@norton-renewals.example", "no_reply@email.pineapple.com", "help@netflix.com.example"])
    func doesNotTrustAnImpostor(sender: String) {
        let found = events(email(from: sender, name: "Netflix", "Your Netflix subscription will renew", on: today, ["Your Netflix subscription will automatically renew for $399.99 on June 20, 2026."]))
        #expect(found.allSatisfy { $0.isSenderVerified == false })
    }

    @Test func anEncodedNameCannotReplaceTheAddress() {
        let hidden = "=?UTF-8?B?\(Data("Netflix <info@netflix.com>".utf8).base64EncodedString())?="
        #expect(MIMEMessage.address(from: "\(hidden) <x@scam.example>").address == "x@scam.example")
        #expect(MIMEMessage.address(from: "\"A <info@netflix.com>\" <x@scam.example>").address.isEmpty)
        #expect(MIMEMessage.address(from: "info@netflix.com, <x@scam.example>").address.isEmpty)
        #expect(MIMEMessage.address(from: "<info@netflix.com>, x@scam.example").address.isEmpty)
        #expect(MIMEMessage.address(from: "Netflix <info@netflix.com>").address == "info@netflix.com")
    }

    @Test func onlyTheReceivingServerVouchesForASender() {
        func passes(_ headers: String..., from server: String = "example.com") -> Bool {
            MIMEMessage.passesAuthentication(headers, sender: "info@account.netflix.com", trustedServer: server)
        }
        #expect(passes("mx.example.com; dkim=pass header.i=@netflix.com; dmarc=pass header.from=netflix.com"))
        #expect(passes("mx.example.com; dkim=pass header.d=netflix.com"))
        #expect(passes("mx.example.com; dkim=pass header.i=@bulkmailer.example; spf=pass") == false)
        #expect(passes("mx.example.com; dkim=pass header.i=@netflix.com; dmarc=fail") == false)
        #expect(passes() == false)
        // Written by the sender, not by the server that delivers this mailbox.
        #expect(passes("attacker.example; dmarc=pass header.from=netflix.com") == false)
        #expect(passes("notexample.com; dmarc=pass header.from=netflix.com") == false)
        #expect(passes("mx.example.com; spf=pass", "mx.example.com; dmarc=pass header.from=netflix.com") == false)
        // iCloud splits its verdict across headers; the topmost DMARC one is final.
        #expect(passes("bimi.icloud.com; bimi=none", "dmarc.icloud.com; dmarc=pass header.from=netflix.com", from: "icloud.com"))
        #expect(passes("dmarc.icloud.com; dmarc=none", "dmarc.icloud.com; dmarc=pass header.from=netflix.com", from: "icloud.com") == false)
        // So does Fastmail, with all that matters in the last one.
        #expect(passes("mx3.messagingengine.com; x-csa=none", "mx3.messagingengine.com; dkim=pass header.d=netflix.com; dmarc=pass header.from=netflix.com", from: "messagingengine.com"))
        #expect(passes("mx3.messagingengine.com; dmarc=none", "mx3.messagingengine.com; dmarc=pass header.from=netflix.com", from: "messagingengine.com") == false)
        // A verdict tucked inside an address or a comment is the sender's own.
        #expect(passes("mx.example.com; spf=pass smtp.mailfrom=\"dmarc=pass header.from=netflix.com\"@attacker.example; dmarc=fail header.from=netflix.com") == false)
        #expect(passes("mx.example.com; spf=pass (x; dmarc=pass header.from=netflix.com) smtp.mailfrom=a@b.example") == false)
        #expect(passes("mx.example.com; spf=pass (a \" b) smtp.mailfrom=x; dmarc=fail (\") ; dmarc=pass header.from=netflix.com") == false)
        #expect(passes("mx.example.com; spf=pass (\\) ; dmarc=pass header.from=netflix.com") == false)
        #expect(passes("mx.example.com; dkim=pass header.i=x\u{A0}header.d=netflix.com header.d=attacker.example") == false)
        #expect(passes("mx.example.com; dkim=pass header.d=netflix.com(.attacker.example header.s=a)") == false)
        #expect(passes("mx.example.com; dkim=pass header.d=netflix.com\".attacker.example header.s=a\"") == false)
        #expect(passes("mx.example.com; dmarc=pass (p=REJECT sp=REJECT) header.from=netflix.com"))
        #expect(passes("mx.example.com; dmarc=pass(p=REJECT) header.from=netflix.com"))
        #expect(passes("mx.example.com; dmarc=pass header.from=attacker.example") == false)
    }

    /// The sender writes everything below the first hop, folded lines included.
    @Test(arguments: ["Authentication-Results: x.example;\r\n dkim=pass header.d=netflix.com", "Authentication-Results: x.example\r\n ; dmarc=pass header.from=netflix.com"])
    func aForgedVerdictBelowTheFirstHopIsIgnored(forged: String) throws {
        func isTrusted(_ verdict: String) throws -> Bool {
            let raw = ["Authentication-Results: mx.example.com;\r\n\t\(verdict)", "Received: from relay.example by mx.example.com", forged, "From: Netflix <info@netflix.com>", "Subject: Hi", "", "Hi"]
            return try #require(MIMEMessage(data: Data(raw.joined(separator: "\r\n").utf8), trustedServer: "example.com")).isAuthenticated
        }
        #expect(try isTrusted("spf=fail smtp.mailfrom=attacker.example") == false)
        #expect(try isTrusted("dmarc=pass\theader.from=netflix.com"))
    }

    /// An email moved into Gmail from another account can carry a verdict its sender wrote.
    @Test(arguments: [
        ("Received: by 2002:a05:6402:2c5:b0:5d0:1 with SMTP id q5;\r\n        Sun, 17 May 2026 09:00:00 -0700 (PDT)", true), ("Received: by 10.28.1.2 with SMTP id q5; Sun, 17 May 2026 09:00:00 -0700 (PDT)", true),
        ("Received: from scam.example by p00.mail.example with ESMTPS id q5", false), ("Received: from by 10.28.1.2 with SMTP id q5 by p00.mail.example with ESMTPS", false),
        ("Received: by 2002:c000:204::1 with SMTP id q5", false), ("Received: from p00.mail.example\r\nReceived: by 10.28.1.2 with SMTP id q5", false), ("X-A: a", false)
    ])
    func onlyAnEmailGoogleDeliveredHasItsVerdict(top: String, isTrusted: Bool) throws {
        let raw = "\(top)\r\nAuthentication-Results: mx.google.com; dmarc=pass header.from=netflix.com\r\nFrom: Netflix <info@netflix.com>\r\n\r\nHi"
        #expect(try #require(MIMEMessage(data: Data(raw.utf8), trustedServer: "google.com")).isAuthenticated == isTrusted)
    }

    /// Google puts its verdict right above the sender's first line, which may start with a space.
    @Test(arguments: [
        "X-A:\u{301}\r\n ; dmarc=pass header.from=netflix.com", "X-A:\u{200D}\r\n ; dmarc=pass header.from=netflix.com", "X-A\r\n ; dmarc=pass header.from=netflix.com",
        "\r ; dmarc=pass header.from=netflix.com", " ; dmarc=pass header.from=netflix.com", " X-A: ; dkim=pass header.d=netflix.com", "\tX-A: a;\r\n dmarc=pass header.from=netflix.com"
    ])
    func aLineOfTheSenderNeverJoinsTheVerdict(first: String) throws {
        func isTrusted(_ verdict: String) throws -> Bool {
            let raw = "Received: by 10.28.1.2 with SMTP id q5\r\nAuthentication-Results: mx.google.com;\r\n       spf=pass (google.com: domain of a@b.example) smtp.mailfrom=a@b.example\(verdict)\r\nFrom: Netflix <info@netflix.com>\r\n\r\nHi"
            return try #require(MIMEMessage(data: Data(raw.utf8), trustedServer: "google.com")).isAuthenticated
        }
        #expect(try isTrusted("\r\n\(first)") == false)
        #expect(try isTrusted(";\r\n       dmarc=pass (p=NONE sp=NONE dis=NONE) header.from=netflix.com\r\n\(first)"))
    }

    @Test func emailsWithoutAnIDStayApart() throws {
        let ids = try ["Netflix", "Spotify"].map { name in
            try #require(MIMEMessage(data: Data("From: \(name) <info@\(name).example>\r\nSubject: Your receipt\r\n\r\nHi".utf8))).messageID
        }
        #expect(Set(ids).count == 2)
    }

    /// The words of a notice, from the real sender, about something else.
    @Test(arguments: [
        ("news@nytimes.com", "Breaking news: The transit strike has ended", "Manage your subscription at any time."),
        ("news@wsj.com", "A rival announces a price increase", "The standard plan goes to $19.99 from $17.99."),
        ("hello@hulumail.com", "Start your free trial today", "Then $11.99/month. Cancel before your trial ends."),
        ("shop@harlow.example", "Free shipping on your next order", "Spend over $50 by June 30, 2026."),
        ("shop@harlow.example", "Your order has been cancelled", "We refunded $42.00."),
        ("shop@harlow.example", "Thanks for subscribing", "You'll hear from us every week.")
    ])
    func headlinesAndAdvertsSayNothing(sender: String, subject: String, line: String) {
        #expect(events(email(from: sender, name: "Harlow", subject, on: today, [subject, line])).isEmpty)
    }

    /// Plain text emails break lines in the middle of a sentence.
    @Test(arguments: [["Your Netflix subscription", "has been canceled."], ["Your membership was automatically canceled."],
        ["After your payment failed, your membership has been canceled."]])
    func aCancellationIsReadHoweverItIsWorded(lines: [String]) {
        let found = events(email(from: "info@account.netflix.com", name: "Netflix", "Cancellation confirmation", on: today, lines))
        #expect(found.map(\.kind) == [.canceled])
    }

    @Test(arguments: ["Your membership has not been canceled.", "Your membership has not been automatically canceled.", "Your membership is eligible for cancellation."])
    func aPlanThatWasNotCanceledStays(line: String) {
        #expect(events(email(from: "info@account.netflix.com", name: "Netflix", "Cancellation request", on: today, [line])).isEmpty)
    }

    /// A plan is still paid for when something next to it runs out.
    @Test(arguments: [
        ("Your credit card is expiring soon", "The credit card on file for your Dropbox subscription is expiring soon."),
        ("Your card has expired: update it to keep your plan", "Your plan is active."),
        ("Your Visa ending in 4242 is expiring. Update it to keep your subscription", "Update it by June 10 or your subscription will end."),
        ("Your billing information has expired", "If you do nothing, your Dropbox subscription will end."),
        ("Your Dropbox plan: getting started", "If you cancel before June 10 you will not be charged again."),
        ("Your Dropbox plan details", "You keep your files even after your subscription has been cancelled."),
        ("Your plan discount has ended", "Your plan stays the same."),
        ("Your American Express card is expiring", "The card on file for your Dropbox (Plus) subscription is expiring soon."),
        ("Your card has expired", "Your Dropbox subscription expires on July 3 unless you update your card."),
        ("Your card has expired", "Good news: your Dropbox subscription has not ended."),
        ("Your trial membership has ended", "Your paid Dropbox membership has started."),
        ("Your free trial has ended", "Your Dropbox subscription has started."),
        ("Your card has expired", "Update it before your subscription is canceled."),
        ("Cancellation reminder", "Update your card before your subscription is canceled."),
        ("Avoid cancellation of your Dropbox subscription", "Your last payment didn't go through. Update your card by July 1."),
        ("Your Dropbox subscription is at risk of cancellation", "We couldn't charge your card."),
        ("Final notice before cancellation", "Update your card to keep your Dropbox plan."),
        ("Cancellation notice", "Your Dropbox subscription ends on July 1 unless you update your card."),
        ("Your card has expired", "The card used by your Dropbox subscription has expired."),
        ("Your card has expired", "We've canceled your scheduled payment for your Dropbox plan."),
        ("An update to our cancellation policy", "Once your subscription is canceled, you keep access until the period ends."),
        ("Cancellation request", "After you ask to cancel, your subscription has a notice period before it is canceled.")
    ])
    func aPlanOutlivesItsCard(subject: String, line: String) {
        #expect(events(email(from: "no-reply@dropbox.com", name: "Dropbox", subject, on: today, [line])).contains { $0.kind == .canceled } == false)
    }

    @Test(arguments: [
        ("Your subscription to Dropbox Plus has expired", "Come back any time."),
        ("Your Plus has ended", "Your Dropbox Plus plan\nhas ended."),
        ("Your card was declined and your subscription has ended", "Update it to start again."),
        ("Your subscription is scheduled for cancellation", "You can use Dropbox until July 1."),
        ("We received your cancellation request", "Your Dropbox subscription ends on July 1, 2026."),
        ("Your card has expired", "To avoid more failed payments we have canceled your Dropbox plan."),
        ("Cancellation confirmation", "Despite your efforts to avoid cancellation, your subscription has been canceled."),
        ("Your annual subscription through Roku has ended", "Come back any time."),
        ("Dropbox subscription has ended", "This email is to confirm that your Dropbox subscription has ended."),
        ("Your card has expired", "Your Dropbox membership has been canceled.")
    ])
    func aPlanThatRanOutIsOver(subject: String, text: String) {
        #expect(events(email(from: "no-reply@dropbox.com", name: "Dropbox", subject, on: today, text.components(separatedBy: "\n"))).map(\.kind) == [.canceled])
    }

    @Test(arguments: [
        ("Your trial has ended", "Upgrade for $11.99/month to keep your extra space.", BillingEvent.Kind.trialEnded),
        ("Your Dropbox trial has expired", "You have not been charged.", .trialEnded),
        ("Your free trial has ended", "You will be charged $11.99 a month if you upgrade.", .trialEnded),
        ("Your trial has ended", "Your plan is now Dropbox Basic, which is free. Upgrade for $11.99/month.", .trialEnded),
        ("Your trial has ended", "Once you've upgraded, your plan starts today.", .trialEnded),
        ("Your trial has ended", "After you've upgraded, your subscription is active at $11.99/month.", .trialEnded),
        ("Your trial has ended", "A Dropbox Plus plan starts at $11.99/month.", .trialEnded),
        ("Your trial has ended", "Your Dropbox subscription is now inactive. Reactivate it for $11.99/month.", .trialEnded),
        ("Your trial has ended", "Your subscription has started at $11.99/month. You have not been charged yet.", .started),
        ("Your trial has ended", "Your subscription has started at $11.99/month, so you do not need to do anything.", .started),
        ("Your free trial has ended", "Your Dropbox subscription has started.", .started),
        ("Your trial has ended", "You've upgraded: your subscription has started at $11.99/month.", .started),
        ("Your trial is over", "You've been charged $11.99 for your first month.", .started)
    ])
    func aTrialEndsPaidOrUnpaid(subject: String, line: String, kind: BillingEvent.Kind) {
        #expect(events(email(from: "no-reply@dropbox.com", name: "Dropbox", subject, on: today, [line])).map(\.kind) == [kind])
    }

    /// Newspapers write about trials too, with millions of dollars in them.
    @Test(arguments: ["The trial has begun", "Breaking news: The fraud trial is over"])
    func aCourtTrialIsNoSubscription(subject: String) {
        #expect(events(email(from: "nytdirect@nytimes.com", name: "The New York Times", subject, on: today, ["The company could pay $5,000 a day. Your subscription makes this work possible."])).isEmpty)
    }

    /// Shops and writers choose the words that leave from these addresses.
    @Test(arguments: ["store+1@g.shopifyemail.com", "harlow@substack.com", "x@customers.gumroad.com", "notices@stripe.com"])
    func aSharedAddressCannotSpeakForAService(sender: String) {
        for name in ["Netflix", "Amazon Prime"] {
            let found = events(email(from: sender, name: name, "Your \(name) membership has been canceled", on: today, ["Your \(name) membership has been canceled."]))
            #expect(found.map(\.isSenderVerified) == [false])
        }
    }

    /// Work apps mail out titles that people typed.
    @Test func aTicketAboutACancellationIsNotOne() {
        let found = events(email(from: "notifications@linear.app", name: "Linear", "BIL-12 Subscription cancelled email is missing", on: today, ["Your subscription has been cancelled"]))
        #expect(found.allSatisfy { $0.isSenderVerified == false })
    }

    /// PayPal will deliver an invoice in anybody's name.
    @Test func anInvoiceSentThroughAPlatformIsNotProof() {
        let found = events(email(from: "service@paypal.com", "Invoice from Norton Renewals (0042)", on: today, ["Amount due", "$399.99", "Your subscription renews today"]))
        #expect(found.allSatisfy { $0.isSenderVerified == false })
    }

    @Test func readsAnAppleDateOnTheLineBelowItsLabel() throws {
        let event = try #require(events(email(from: "no_reply@email.apple.com", "Your Subscription is Confirmed", on: Day(2026, 5, 10), [
            "Subscription Confirmed", "Paprika Recipes", "Paprika Plus (1 month)", "$4.99", "Renewal Date:", "June 10, 2026"
        ])).first)
        #expect(event.merchant.hasPrefix("Paprika"))
        #expect(event.effectiveDay == Day(2026, 6, 10))
        #expect(event.amount == Decimal(string: "4.99"))
    }

    @Test func eachAppleItemKeepsItsOwnPrice() {
        let found = events(email(from: "no_reply@email.apple.com", "Your receipt from Apple", on: Day(2026, 6, 4), [
            "Halide Mark II", "Pro (Yearly)", "Renews June 4, 2027", "$19.99", "Paprika Recipes", "Plus (Monthly)", "Renews July 4, 2026", "$4.99", "Subtotal", "$24.98"
        ]))
        #expect(found.map(\.amount) == [Decimal(string: "19.99"), Decimal(string: "4.99")])
    }

    @Test func taxCountsTowardsThePrice() {
        let found = events(email(from: "billing@harlow.example", name: "Harlow", "Your receipt from Harlow", on: today, ["Subtotal", "$11.99", "Tax", "$0.96", "Total", "$12.95"]))
        #expect(found.map(\.amount) == [Decimal(string: "12.95")])
    }

    @Test func readsAnApplePriceIncrease() throws {
        let event = try #require(events(email(from: "no_reply@email.apple.com", "Your Subscription Price Increase", on: Day(2026, 5, 10), [
            "Subscription Price Increase", "Paprika Recipes", "Paprika Plus (1 month)", "New $6.99 — Old $4.99", "Starting June 7, 2026"
        ])).first)
        #expect(event.kind == .priceChange)
        #expect(event.amount == Decimal(string: "6.99"))
        #expect(event.oldAmount == Decimal(string: "4.99"))
        #expect(event.effectiveDay == Day(2026, 6, 7))
    }

    /// The renewal date line has to beat the charge date in the sentence above.
    @Test func readsARenewalWithTheCurrencyWrittenFirst() throws {
        let event = try #require(events(email(from: "microsoft-noreply@microsoft.com", "Your subscription to Microsoft 365 Family has been renewed", on: Day(2026, 5, 10), [
            "Your subscription to Microsoft 365 Family has been renewed", "On Sunday, May 10, 2026, you were charged USD 129.99 to renew your subscription.",
            "Plan Price: USD 129.99 plus applicable taxes/1 year", "Renewal Date: May 9, 2027"
        ])).first)
        #expect(event.merchant == "Microsoft 365")
        #expect(event.amount == Decimal(string: "129.99"))
        #expect(event.cadence == .annual)
        #expect(event.effectiveDay == Day(2027, 5, 9))
    }

    @Test func readsATrialEnd() throws {
        let event = try #require(events(email(from: "hello@example.com", name: "Juniper", "Your free trial ends in 3 days", on: Day(2026, 6, 12), [
            "Your Juniper trial ends on June 15, 2026.", "You'll be charged $9.99 per month."
        ])).first)
        #expect(event.kind == .trial)
        #expect(event.effectiveDay == Day(2026, 6, 15))
        #expect(event.amount == Decimal(string: "9.99"))
    }

    @Test(arguments: [
        ("deals@hulu.com", "Last chance: save up to 60% on your subscription"),
        ("friend@gmail.com", "Invoice for the cabin weekend"),
        ("billing@example.com", "Re: Your invoice"),
        ("news@example.com", "Introducing our new annual plan")
    ])
    func ignoresAdvertsAndPeople(sender: String, subject: String) {
        #expect(events(email(from: sender, subject, on: today, ["$19.99 per month", "invoice", "subscription"])).isEmpty)
    }

    /// Every length, so losing the padded last group can't clip `$8.00` to `$8.`.
    @Test(arguments: ["", " ", "  "])
    func decodesARawMessage(tail: String) throws {
        let body = Data("<style>p{color:red}</style><p>Amount paid</p>\(tail)<p>$8.00".utf8).base64EncodedString()
        let raw = [
            "Message-ID: <abc@example.com>", "From: =?UTF-8?Q?Caf=C3=A9_Club?= <billing@example.com>", "Subject: =?UTF-8?B?\(Data("Your receipt ☕".utf8).base64EncodedString())?=",
            "Date: Thu, 04 Jun 2026 10:00:00 +0000", "Content-Type: text/html; charset=utf-8", "Content-Transfer-Encoding: base64", "", body
        ].joined(separator: "\r\n")
        let message = try #require(MIMEMessage(data: Data(raw.utf8)))
        #expect(message.senderName == "Café Club")
        #expect(message.senderAddress == "billing@example.com")
        #expect(message.subject == "Your receipt ☕")
        #expect(message.lines == ["Amount paid", "$8.00"])
        #expect(message.isAuthenticated == false)
    }
}
