import Foundation

/// What one email says about a subscription.
public struct BillingEvent: Sendable, Identifiable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable {
        case charge, renewalNotice, started, trial, canceled, priceChange, paymentFailed
        /// A trial that ran out without a word about being charged.
        case trialEnded
    }

    public var id: String
    public var day: Day
    public var kind: Kind
    public var merchant: String
    public var serviceID: String?
    public var plan: String?
    public var amount: Decimal?
    public var oldAmount: Decimal?
    public var currency: String?
    public var cadence: Cadence?
    /// Renewal day, trial end, or last day of access after cancelling.
    public var effectiveDay: Day?
    /// The email itself says this bills again, rather than being a plain receipt.
    public var provesRecurring: Bool
    /// The sender's address belongs to the business it writes about. Anyone can
    /// write "your subscription renews for $399", so an event without this may
    /// raise a question but never adds or changes a subscription by itself.
    public var isSenderVerified: Bool
    /// The app store or wallet that sent it, since only that store's bank lines
    /// can belong to it.
    public var store: Descriptor.Processor?
    public var subject: String
}

/// Reads billing emails with rules, not a model, so results are repeatable and
/// nothing leaves the device.
public struct BillingEmailParser: Sendable {
    let catalog: ServiceCatalog

    public init(catalog: ServiceCatalog = .standard) {
        self.catalog = catalog
    }

    /// Whether an email could be about billing, judged without reading its body.
    public func isWorthOpening(subject: String, sender: String) -> Bool {
        let domain = sender.split(separator: "@").last.map(String.init) ?? ""
        // People discuss invoices; companies send them.
        guard Self.personalDomains.contains(domain) == false, subject.firstMatch(of: /^(re|fwd?):/.ignoresCase()) == nil else { return false }
        return Self.ignoredSenders.contains(where: sender.contains) == false
    }

    public func events(in message: MIMEMessage) -> [BillingEvent] {
        guard let date = message.date else { return [] }
        let day = Day(date)
        let subject = message.subject
        let domain = message.senderAddress.split(separator: "@").last.map(String.init) ?? ""
        guard isWorthOpening(subject: subject, sender: message.senderAddress) else { return [] }

        let lines = Array(message.lines.prefix(160))
        let text = ([subject] + lines).joined(separator: "\n").lowercased()
        if Self.domain(domain, belongsTo: "apple.com") { return appleEvents(message, lines: lines, text: text, day: day) }

        let prose = Self.unwrapped([subject] + lines)
        guard var kind = kind(subject: subject.lowercased(), text: prose, isKnownBiller: isBiller(domain)) else { return [] }
        let merchant = merchant(message: message, subject: subject, lines: lines, domain: domain)
        if kind == .trial {
            let hasDay = Self.effectiveDay(in: [subject] + lines, kind: .trial, sent: day) != nil
            guard Self.isReadersTrial(subject: subject.lowercased(), text: prose, name: merchant.name.lowercased(), hasDay: hasDay) else { return [] }
            if let next = Self.afterTrial(subject: subject.lowercased(), text: prose) { kind = next }
        }
        let words = Self.recurringWords.filter { text.contains($0) }
        let period = Self.billingPeriod(in: lines)
        let money = Self.amount(in: lines, kind: kind)
        let effective = kind == .trialEnded ? nil : Self.effectiveDay(in: [subject] + lines, kind: kind, sent: day)
        guard Self.isAboutReader(kind, subject: subject.lowercased(), text: prose, hasDay: effective != nil, hasPrice: money != nil) else { return [] }
        guard merchant.name.isEmpty == false else { return [] }

        var cadence = Self.cadence(in: text, subject: subject.lowercased()) ?? period
        if cadence == nil, kind == .charge, let effective { cadence = Cadence.nearest(toDays: effective - day) }
        let proves = [.charge, .paymentFailed].contains(kind) == false || period != nil || words.isEmpty == false && (effective != nil || words.count >= 2 || subject.lowercased().contains("subscri"))

        return [BillingEvent(
            id: message.messageID,
            day: day,
            kind: kind,
            merchant: merchant.name,
            serviceID: merchant.service?.id,
            plan: Self.plan(in: lines, subject: subject, merchant: merchant.name),
            amount: money?.new,
            oldAmount: money?.old,
            currency: money?.currency,
            cadence: cadence,
            effectiveDay: effective,
            provesRecurring: proves,
            isSenderVerified: message.isAuthenticated && isVerified(kind, from: message.senderAddress, domain: domain, merchant: merchant.name, service: merchant.service, subject: subject),
            store: Self.domain(domain, belongsTo: "google.com") ? .google : Self.domain(domain, belongsTo: "paypal.com") ? .paypal : nil,
            subject: subject
        )]
    }

    // MARK: Sender

    /// `billing.apple.com` belongs to `apple.com`; `pineapple.com` does not.
    private static func domain(_ domain: String, belongsTo owner: String) -> Bool {
        domain == owner || domain.hasSuffix("." + owner)
    }

    private static func isPlatform(_ domain: String) -> Bool {
        platforms.contains { Self.domain(domain, belongsTo: $0) }
    }

    private static func isMultiProduct(_ domain: String) -> Bool {
        multiProductDomains.contains { Self.domain(domain, belongsTo: $0) }
    }

    private func isVerified(_ kind: BillingEvent.Kind, from address: String, domain: String, merchant: String, service: Service?, subject: String) -> Bool {
        let mailbox = address.prefix { $0 != "@" }
        // Writers there choose their own subject lines, and mail from the site.
        if Self.publishers.contains(where: { Self.domain(domain, belongsTo: $0) }), Self.publisherMailboxes.contains(String(mailbox)) == false { return false }
        // Their mail repeats titles people typed: "Subscription cancelled email is missing".
        if kind != .charge, Self.workApps.contains(where: { Self.domain(domain, belongsTo: $0) }) { return false }
        if let service, service.domains.contains(where: { Self.domain(domain, belongsTo: $0) }), Self.isMultiProduct(domain) == false { return true }
        // Anyone can have PayPal or Stripe send an invoice in any name. A
        // receipt means money really moved. News about a well-known service has
        // to come from that service.
        if Self.isPlatform(domain) {
            guard Self.anyoneCanWrite.contains(where: { Self.domain(domain, belongsTo: $0) }) == false, subject.lowercased().contains("invoice") == false else { return false }
            return kind == .charge || service == nil
        }
        // Google and Microsoft also mail out forms and shared reports.
        if Self.isMultiProduct(domain) {
            return Self.billingMailboxes.contains(where: mailbox.contains)
        }
        guard service == nil else { return false }
        // A small shop has no brand to imitate; its own name as the domain will do.
        let labels = domain.split(separator: ".").dropLast()
        let isCountrySuffix = labels.count > 1 && labels.last.map { ["co", "com", "org", "net", "ac"].contains($0) } == true
        let owner = Self.plain(String(isCountrySuffix ? labels[labels.endIndex - 2] : labels.last ?? ""))
        let words = merchant.split(separator: " ").map { Self.plain(String($0)) }
        return owner.count >= 3 && (owner == words.joined() || owner == words.first)
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Open invoicing, and stores that write their own mail from a shared address.
    private static let anyoneCanWrite = [
        "paypal.com", "square.com", "squareup.com", "mercurypay.com", "shopifyemail.com", "gumroad.com", "lemonsqueezy-mail.com", "sealsubscriptions-email.com"
    ]
    private static let publishers = ["substack.com", "patreon.com", "medium.com", "beehiiv.com", "ghost.io", "buttondown.com", "kickstarter.com"]
    private static let publisherMailboxes: Set<String> = ["no-reply", "noreply", "billing", "receipts", "payments"]
    private static let workApps = ["github.com", "gitlab.com", "linear.app", "asana.com", "trello.com", "atlassian.com", "atlassian.net", "sentry.io", "getsentry.com", "slack.com", "notion.so"]
    private static let billingMailboxes = [
        "payments", "googleplay", "googleone", "workspace", "billing", "microsoft-noreply", "auto-confirm", "digital-no-reply", "prime"
    ]

    // MARK: Kind

    private func kind(subject: String, text: String, isKnownBiller: Bool) -> BillingEvent.Kind? {
        for (kind, phrases) in Self.subjectRules where phrases.contains(where: subject.contains) {
            // "Your Premium has ended" leaves it to the body to say of what.
            if kind == .canceled, Self.saysPlanEnded(subject) == false, subject.contains("cancel") || Self.saysOwnPlanEnded(text.prefix(2500), already: true) == false { continue }
            // "Special offer: your renewal" is an advert wherever it came from.
            if kind != .priceChange, Self.promotional.contains(where: subject.contains) { return nil }
            return kind
        }
        if Self.promotional.contains(where: subject.contains) { return nil }
        // A vague subject ("Thanks, Sam!") needs the body to be a real receipt.
        let head = String(text.prefix(1800))
        guard isKnownBiller || head.contains("receipt") || head.contains("invoice") || head.contains("subscription") else { return nil }
        for (kind, phrases) in Self.bodyRules {
            let found = phrases.compactMap { head.range(of: $0) }
            if kind == .canceled ? found.contains(where: { Self.saysPlanEnded(at: $0, in: head[...]) }) : found.isEmpty == false { return kind }
        }
        return nil
    }

    /// A headline ("the shutdown has ended") or an advert ("start your free
    /// trial") can use the same words as a notice. Only a receipt speaks for
    /// itself; anything that would change a plan has to be about the reader's own.
    private static func isAboutReader(_ kind: BillingEvent.Kind, subject: String, text: String, hasDay: Bool, hasPrice: Bool) -> Bool {
        let body = text.prefix(2500)
        let mentionsOwn = { (text: Substring) in text.firstMatch(of: ownPlan) != nil }
        switch kind {
        // `isReadersTrial` has already looked at trials.
        case .charge, .paymentFailed, .trial, .trialEnded: return true
        case .renewalNotice:
            let isStated = ["subscription", "membership", "renewal", "to continue your"].contains(where: subject.contains)
            return (hasDay || isStated) && (mentionsOwn(subject[...]) || mentionsOwn(body) || bodyRules.contains { $0.0 == kind && $0.1.contains(where: body.contains) })
        case .started:
            guard mentionsOwn(subject[...]) || mentionsOwn(body) || subject.contains("subscri") else { return false }
            return hasDay || hasPrice || mentionsOwn(subject[...]) && ["newsletter", "mailing list", "our list"].contains(where: body.contains) == false
        case .priceChange: return mentionsOwn(subject[...]) || body.firstMatch(of: ownPrice) != nil
        case .canceled: return mentionsOwn(subject[...]) || saysOwnPlanEnded(body)
        }
    }

    /// "The trial is over" in a newspaper's email is about a court.
    private static func isReadersTrial(subject: String, text: String, name: String, hasDay: Bool) -> Bool {
        let isOwn = { (text: Substring) in
            text.matches(of: trialState).contains {
                let before = sentence(around: $0.range, in: text).upTo.dropLast($0.output.count)
                if before.firstMatch(of: /\b(?:your (?:[^\s.!?:]+ ){0,7}?|free )$/) != nil { return true }
                guard name.isEmpty == false, let named = before.range(of: name, options: .backwards) else { return false }
                let between = before[named.upperBound...]
                return between.hasPrefix(":") == false && between.split(separator: " ").count <= 3
            }
        }
        return isOwn(subject[...]) || (hasDay || subject.firstMatch(of: trialState) != nil) && isOwn(text.prefix(2500))
    }

    /// "Your trial has ended" is followed by a paid plan or by nothing.
    private static func afterTrial(subject: String, text: String) -> BillingEvent.Kind? {
        // Anyone can send a long email, and these patterns take their time.
        let text = text.prefix(2500)
        guard let stated = subject.firstMatch(of: trialState) ?? text.firstMatch(of: trialState), stated.output.firstMatch(of: /(?:ended|expired|is over)$/) != nil else { return nil }
        let isPaid = text.matches(of: planStart).contains {
            let (upTo, rest) = sentence(around: $0.range, in: text)
            guard upTo.firstMatch(of: /\b(?:if|unless|not|never|would|free(?! trial)|upgrad(?:e|es|ing)|subscribe|reactivate|choose|(?:once|when|until) you(?:'\w+)?|(?:once|after) (?:you(?:'\w+| have)? )?upgraded)\b|n't\b/) == nil else { return false }
            // "You will be charged $11.99 if you upgrade" is an offer.
            return $0.output.firstMatch(of: /^be |\b(?:starts|begins)\b/) == nil || rest.firstMatch(of: /\b(?:if|unless|upgrade|subscribe|(?:once|when|until|after) you(?:'\w+)?)\b/) == nil
        }
        return isPaid ? .started : .trialEnded
    }

    private static func saysOwnPlanEnded(_ body: Substring, already isPast: Bool = false) -> Bool {
        body.matches(of: ownEnding).contains { found in
            saysPlanEnded(at: found.range, in: body) && (isPast == false || sentence(around: found.range, in: body).upTo.firstMatch(of: hasEnded) != nil)
        }
    }

    /// "You will not be charged again if you cancel today" has not happened yet.
    private static func saysPlanEnded(at range: Range<Substring.Index>, in text: Substring) -> Bool {
        let (upTo, rest) = sentence(around: range, in: text)
        if text[range].firstMatch(of: /\b(?:will|(?:ends|expires) on)\b/) != nil, rest.firstMatch(of: /\b(?:if|unless)\b/) != nil { return false }
        return saysPlanEnded(String(upTo))
    }

    /// "Your Visa is expiring", "once your plan is cancelled" and "has not been
    /// cancelled" use the words of a cancellation about a plan that goes on.
    /// "After your payment failed, your plan has been cancelled" is a real one.
    private static func saysPlanEnded(_ sentence: String) -> Bool {
        if sentence.contains("cancel") {
            // "Despite your efforts to avoid cancellation, your plan has been canceled."
            let isWarning = sentence.firstMatch(of: cancelWarning) != nil && sentence.firstMatch(of: /\b(?:has|have|was) (?:\w+ ){0,2}cancell?ed$/) == nil
            return isWarning == false && sentence.firstMatch(of: notCancelled) == nil && sentence.firstMatch(of: laterCancelled) == nil
        }
        guard sentence.firstMatch(of: /expir|\bend(?:s|ed)?\b/) != nil else { return true }
        // What runs out has to be the plan, not the card for it or its trial.
        guard sentence.firstMatch(of: /^\W*(?:if|unless|until|before|otherwise|to|(?:once|when|after)(?![^,]*, .*\bhas (?:now )?(?:ended|expired)))\b|\bunless\b/) == nil,
              let ending = sentence.firstMatch(of: planEnding) else { return false }
        let before = sentence[..<ending.range.lowerBound].replacing(/\([^)]*\)/, with: "")
        return before.firstMatch(of: /(?:\btrial|\b(?:for|on|with|to|of|in|by|under|behind|or)(?:\s+(?!(?:and|that|but|so)\b)[^\s,:;.!?]+){0,4})\s+$/) == nil
    }

    /// The sentence up to the end of the range, and what is left of it. The dot
    /// in "$11.99" ends nothing.
    private static func sentence(around range: Range<Substring.Index>, in text: Substring) -> (upTo: Substring, rest: Substring) {
        let isStop = { (index: Substring.Index) in
            let next = text.index(after: index)
            return text[index] == "\n" || ".!?".contains(text[index]) && (next == text.endIndex || text[next].isWhitespace)
        }
        let start = text[..<range.lowerBound].indices.last(where: isStop).map(text.index(after:)) ?? text.startIndex
        let end = text[range.upperBound...].indices.first(where: isStop) ?? text.endIndex
        return (text[start..<range.upperBound], text[range.upperBound..<end])
    }

    /// Puts wrapped sentences back together: a line that starts in lowercase
    /// carries on the one above. Separate parts of an email stay apart.
    private static func unwrapped(_ lines: [String]) -> String {
        lines.reduce(into: "") { text, line in
            text += (line.first?.isLowercase == true ? " " : "\n") + line
        }.lowercased()
    }

    nonisolated(unsafe) private static let ownPlan = /\byour (?:[^\s.!?]+ ){0,7}?(?:subscription|membership|plan|trial|auto-renew\w*)\b/
    nonisolated(unsafe) private static let trialState =
        /\btrial (?:(?:period|membership|subscription|plan) )?(?:has started|started|has begun|is active|is now active|is ending|is about to end|is almost over|ends|will end|expires|will expire|will convert|has ended|ended|has expired|expired|is over)\b/
    nonisolated(unsafe) private static let planStart =
        /\b(?:your (?:[^\s.!?]+ ){0,6}?(?:subscription|membership|plan) (?:has (?:now |just )?(?:started|begun)|(?:starts|begins|started) (?:today|now|on)|is (?:now )?active)|(?:been|be|was|were|we|we've|we have) (?:charged|billed))\b/
    nonisolated(unsafe) private static let planEnding =
        /\b(?:subscription|membership|plan|auto-renew\w*)(?: \([^)\n]*\))?(?: period| term)?(?: (?:to|for|with|through|via) (?:(?! (?:not|has|is|was|will|\w+n't)\b)[^\n.!?:,]){1,30})?(?: (?:has|is|was|will|will not renew and|now|already|just|officially|automatically))* (?:expir\w+|ends?|ended)\b/
    nonisolated(unsafe) private static let notCancelled =
        /(?:\bnot|n't|\bnever) (?:\w+ ){0,2}cancel|^\W*(?:if|unless|until|before) |^\W*(?:once|when|after) (?![^,]*, .*\b(?:has|have|was|we) (?:\w+ ){0,2}cancell?ed)/
    nonisolated(unsafe) private static let laterCancelled =
        /\b(?:if|once|when|after|until) your (?:\w+ ){0,4}(?:subscription|membership|plan)\b[^,]* cancel|\bbefore your (?:\w+ ){0,4}(?:subscription|membership|plan) (?:is|gets|will) |cancell?ation (?:policy|policies|terms|fee)/
    /// "Avoid cancellation of your plan" comes with a card that was turned down.
    nonisolated(unsafe) private static let cancelWarning =
        /\b(?:avoid|avoiding|prevent|stop) (?:(?!(?:we|we've|has|have|is|was)\b)[^\s,]+ ){0,6}cancel|\brisk of (?:being )?cancel|\bbefore cancell?ation\b(?! takes)/
    nonisolated(unsafe) private static let hasEnded = /\b(?:ended|expired|(?:has|have|was) (?:\w+ ){0,2}cancell?ed)$|\bwe(?:'ve| have)? (?:\w+ ){0,2}cancell?ed your\b/
    nonisolated(unsafe) private static let ownPrice =
        /\b(?:price (?:of|for) your|your (?:new |current |monthly |yearly |annual |subscription |membership |plan )*(?:price|rate|cost)|your [^\n.!?]{0,60}(?:subscription|membership|plan) (?:price|will (?:increase|change|cost|go up|renew at)|is (?:increasing|changing|going up)))\b/
    nonisolated(unsafe) private static let ownEnding =
        #/
        \b(?:
        your\ [^\n.!?]{0,60}(?:subscription|membership|plan|trial|auto-renew\w*)[^\n.!?]{0,40}(?:
            (?:has|have|was|is|been|now)\ (?:(?:been|now|just|\w+ly)\ ){0,2}cancell?ed
            |ended|has\ expired|is\ expiring|expires\ on|ends\ on|will\ end|will\ expire
            |will\ not\ (?:auto-)?renew|won't\ (?:auto-)?renew|turned\ off|is\ off
        )
        |(?:cancell?ed|ended)\ your\ (?:(?!(?:payment|order|for|of|on|with)\b)[^\s.!?]+\ ){0,8}?(?:subscription|membership|plan|trial|auto-renew\w*)
        |you\ will\ not\ be\ charged\ again
        )
        /#

    private func isBiller(_ domain: String) -> Bool {
        Self.isPlatform(domain) || catalog.service(domain: domain) != nil
    }

    static let subjectRules: [(BillingEvent.Kind, [String])] = [
        (.canceled, [
            "will not renew", "won't renew", "has been cancel", "been canceled", "been cancelled", "subscription cancel", "membership cancel",
            "cancellation", "is expiring", "has expired", "has ended", "now expired", "now ended", "subscription ended", "you've canceled", "you've cancelled", "you canceled", "you cancelled",
            "sorry to see you go", "auto-renewal turned off", "auto-renew is off"
        ]),
        (.priceChange, ["price increase", "price change", "price is changing", "price is going up", "price update", "plan price", "new price", "changes to your subscription price", "pricing change"]),
        (.trial, ["trial is", "trial has", "trial ends", "trial ended", "trial expired", "trial will end", "trial started", "free trial", "trial expires", "your trial", "trial period"]),
        (.paymentFailed, [
            "payment failed", "failed payment", "payment was unsuccessful", "unsuccessful payment", "couldn't process your payment", "could not process your payment",
            "problem with your subscription payment", "payment declined", "unable to process your payment", "update your payment", "payment is past due", "trouble processing your payment"
        ]),
        (.renewalNotice, [
            "will renew", "renew soon", "renewing soon", "is renewing", "renews soon", "renews on", "renews in", "automatically renew", "auto-renew", "upcoming renewal", "renewal notice",
            "renewal reminder", "subscription renewal", "upcoming subscription", "soon be charged", "upcoming charge", "upcoming payment", "upcoming invoice", "next order", "subscription management reminder",
            "membership renewal", "upcoming order"
        ]),
        (.started, [
            "subscription is confirmed", "subscription confirmed", "subscription confirmation", "thanks for subscribing", "thank you for subscribing", "subscription was accepted", "subscription created",
            "subscription has started", "you're subscribed", "you are subscribed", "subscription is active", "subscription activated", "subscription has been resumed", "membership is active", "welcome to your membership"
        ]),
        (.charge, [
            "receipt", "invoice", "payment confirmation", "payment received", "payment successful", "successful payment", "has been renewed", "was renewed", "have been renewed", "thanks for your payment",
            "thank you for your payment", "subscription charge", "charge is confirmed", "your payment to", "you sent a payment", "automatic payment", "billing statement", "payment processed", "order confirmation"
        ])
    ]

    private static let bodyRules: [(BillingEvent.Kind, [String])] = [
        (.canceled, ["your subscription has been cancel", "subscription will not renew", "you will not be charged again", "we've canceled your", "we've cancelled your"]),
        (.trial, ["free trial has started", "your free trial ends", "your trial ends", "trial will end on"]),
        (.renewalNotice, ["will automatically renew on", "will renew on", "will be charged on", "your next subscription order"]),
        (.charge, ["amount paid", "you paid", "payment receipt", "receipt number", "receipt #", "invoice number", "total charged", "has been renewed", "we charged your"])
    ]

    private static let promotional = [
        "% off", "% discount", "save up to", "deal", "last chance", "special offer", "limited time", "introducing", "black friday", "cyber monday", "gift card", "expires tomorrow", "amex offer",
        "webinar", "newsletter subscription", "refund", "upgrade to", "win back", "come back", "finish your", "finish setting", " viewed ", " commented", " mentioned you", " shared "
    ]

    private static let recurringWords = [
        "subscription", "renews", "renewal", "renew on", "auto-renew", "automatically renew", "next billing", "next payment", "next charge", "billing period", "per month", "/month", "/mo", "per year", "/year", "/yr",
        "membership", "monthly plan", "annual plan", "yearly plan", "billed monthly", "billed annually", "recurring", "cancel anytime"
    ]

    private static let personalDomains: Set<String> = [
        "gmail.com", "googlemail.com", "icloud.com", "me.com", "mac.com", "outlook.com", "hotmail.com", "live.com", "msn.com", "yahoo.com", "proton.me", "protonmail.com", "aol.com", "fastmail.com", "hey.com"
    ]

    // QuickBooks relays invoices from tradespeople, not its own bills.
    private static let ignoredSenders = ["notifications@github.com", "@notification.intuit.com", "calendar-notification@google.com", "noreply@medium.com", "@reply.", "jobalerts"]
    /// Companies that send receipts for many businesses, plus Apple. Their mail
    /// is worth finding whatever its subject says.
    public static let billingSenders = platforms + ["apple.com"]
    static let platforms = [
        "stripe.com", "paddle.com", "paddle.net", "lemonsqueezy.com", "lemonsqueezy-mail.com", "fastspring.com", "gumroad.com", "paypal.com", "recurly.com", "chargebee.com", "skio.com",
        "sealsubscriptions-email.com", "rechargepayments.com", "rechargeapps.com", "shopifyemail.com", "polar.sh", "creem.io", "square.com", "squareup.com", "mercurypay.com"
    ]

    // MARK: Merchant

    private func merchant(message: MIMEMessage, subject: String, lines: [String], domain: String) -> (name: String, service: Service?) {
        let isPlatform = Self.isPlatform(domain)
        // "Insurance" covers many insurers, so it names none of them.
        let sender = isPlatform ? nil : catalog.service(domain: domain).flatMap { $0.isGeneric ? nil : $0 }
        if let sender, sender.kind != .mixed { return (sender.name, sender) }
        // Google, Microsoft and Amazon bill for many products from one address.
        if Self.isMultiProduct(domain), let service = resolved(subject).service {
            return (service.name, service)
        }
        if let name = Self.merchantName(in: subject) { return resolved(name) }
        if let sender { return (sender.name, sender) }
        if let name = Self.merchantName(in: lines.prefix(40).joined(separator: " ")) { return resolved(name) }

        let senderName = Self.tidy(message.senderName)
        let isPlatformName = isPlatform && Self.platforms.contains { platform in
            senderName.lowercased().replacing(" ", with: "").contains(platform.split(separator: ".")[0].prefix(6))
        }
        if Self.isPlausible(senderName), isPlatformName == false { return resolved(senderName) }
        if isPlatform { return ("", nil) }
        let label = domain.split(separator: ".").dropLast().last.map(String.init) ?? domain
        return resolved(label.prefix(1).uppercased() + label.dropFirst())
    }

    private static func merchantName(in text: String) -> String? {
        for pattern in merchantPatterns {
            guard let raw = text.firstMatch(of: pattern)?.output[1].substring else { continue }
            let name = tidy(String(raw))
            if isPlausible(name) { return name }
        }
        return nil
    }

    private static func isPlausible(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard name.count >= 2 || name == "X", genericNames.contains(lower) == false else { return false }
        return [" is ", " are ", "receipt", "your ", "invoice", "@"].contains(where: lower.contains) == false
    }

    private static let multiProductDomains = ["google.com", "microsoft.com", "amazon.com", "amazon.ca", "amazon.co.uk"]

    private func resolved(_ name: String) -> (name: String, service: Service?) {
        guard let service = catalog.service(named: name), service.kind != .spending, service.isGeneric == false else { return (name, nil) }
        return (service.name, service)
    }

    nonisolated(unsafe) private static let merchantPatterns: [Regex<AnyRegexOutput>] = [
        #"(?i)receipt from (.{1,60}?)(?:\s*(?:#|\[#|\.$|$| - | paid))"#,
        #"(?i)your subscription to (.{2,60}?) (?:has been|will|is|was)"#,
        #"(?i)friendly reminder that (?:your )?(.{2,60}?) subscription"#,
        #"(?i)continue your (.{2,60}?) subscription"#,
        #"(?i)(?:payment of .{3,20} to|payment to|paid to|automatic payment to) (.{2,60}?)(?:\.|$| was| has| on )"#,
        #"(?i)^your (.{2,60}?) (?:subscription )?(?:receipt|invoice|payment receipt)"#,
        #"(?i)^your (.{2,60}?) (?:subscription|membership|plan|trial|free trial)\b"#,
        #"(?i)invoice from (.{2,60}?)(?:\s*(?:#|\[#|$| - |\())"#,
        #"(?i)subscription (?:charge is confirmed )?from (.{2,60}?)(?:$|[.!])"#,
        #"(?i)thank(?:s| you) for (?:subscribing to|choosing|your payment to) (.{2,60}?)(?:$|[.!,])"#
    ].compactMap { try? Regex($0) }

    private static let genericNames: Set<String> = [
        "", "billing", "support", "no-reply", "noreply", "info", "team", "help", "hello", "invoice", "receipts", "orders", "new", "upcoming", "monthly", "annual", "free", "premium", "current", "next", "order", "payment",
        "latest", "notifications", "accounts", "account", "customer service", "paid", "purchase", "your"
    ]

    static func tidy(_ raw: String) -> String {
        // No name is longer, and these patterns slow down sharply on padding.
        var name = String(raw.prefix(120)).trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'“”.,:;!-–—[]"))
        if let match = name.firstMatch(of: /\((?:dba|formerly)\s+([^)]+)\)/.ignoresCase()) { name = String(match.1) }
        name = name.replacing(/\s*\(.*?\)/, with: "")
        name = name.replacing(/[,]?\s+(inc|llc|ltd|pbc|gmbh|b\.?v|corp|co|limited|s\.a|ab|oy|pty ltd)\.?$/.ignoresCase(), with: "")
        name = name.replacing(/\s+(billing|support|team|receipts?|payments?|accounts?|customer (care|service)|notifications?|membership|memberships)$/.ignoresCase(), with: "")
        name = name.replacing(/^(the team at|team|from)\s+/.ignoresCase(), with: "")
        name = String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.isEmojiPresentation == false }))
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,.-–—"))
        // Shouted names read badly next to the rest of the list.
        if name.count > 4, name == name.uppercased(), name.contains(where: \.isLetter) { name = name.capitalized }
        return name
    }

    private static func plan(in lines: [String], subject: String, merchant: String) -> String? {
        let body = lines.prefix(40).joined(separator: " ")
        for pattern in planPatterns {
            guard let raw = body.firstMatch(of: pattern)?.output[1].substring else { continue }
            let plan = tidy(String(raw))
            if plan.count >= 2, plan.count <= 48, plan.lowercased() != merchant.lowercased() { return plan }
        }
        return nil
    }

    nonisolated(unsafe) private static let planPatterns: [Regex<AnyRegexOutput>] = [
        #"(?i)subscription for (.{2,48}?) will"#, #"(?i)\bplan:\s*(.{2,40}?)(?:\s{2}|$| amount| price| next| billing| total)"#
    ].compactMap { try? Regex($0) }

    // MARK: Apple

    /// Apple lists each item as a block that ends in `Renews <date>` and a price.
    private func appleEvents(_ message: MIMEMessage, lines: [String], text: String, day: Day) -> [BillingEvent] {
        let (subject, id) = (message.subject, message.messageID)
        let lowerSubject = subject.lowercased()
        let kind: BillingEvent.Kind
        if lowerSubject.contains("price increase") || lowerSubject.contains("price change") {
            kind = .priceChange
        } else if lowerSubject.contains("expiring") || lowerSubject.contains("cancel") || lowerSubject.contains("expired") {
            kind = .canceled
        } else if lowerSubject.contains("confirmed") {
            kind = .started
        } else if lowerSubject.contains("renew") {
            kind = .renewalNotice
        } else if lowerSubject.contains("receipt") || lowerSubject.contains("invoice") {
            kind = .charge
        } else {
            return []
        }

        var events: [BillingEvent] = []
        var blockStart = 0
        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            let isDateLine = Self.appleDateLabels.contains(where: lower.hasPrefix)
            if isDateLine == false, lower.hasSuffix(":") || lower.contains("@") || lower.contains("apple account") || lower.contains("order id") || lower.contains("document") || Self.appleHeadings.contains(lower) {
                blockStart = index + 1
                continue
            }
            guard isDateLine, index > blockStart else { continue }
            let block = lines[blockStart..<index].filter { Self.money(in: $0).isEmpty && Self.day(in: $0) == nil }
            guard let title = block.first else { continue }
            // The price can follow the date, but never past the next item's date.
            let end = kind == .priceChange ? min(lines.count, index + 5) : Self.appleItemEnd(lines, start: blockStart, dateLine: index)
            let nearby = lines[blockStart..<end].joined(separator: "\n")
            let amounts = Self.money(in: nearby)
            let app = Self.tidy(String(title.split(separator: /\s[-–—:|]\s|:\s|-(?=[A-Z])/, maxSplits: 1).first ?? title[...]))
            let detail = block.dropFirst().last
            let service = resolved(app).service ?? detail.flatMap { resolved($0).service }
            let effective = Self.day(in: line) ?? (index + 1 < lines.count ? Self.day(in: lines[index + 1]) : nil)
            var new = amounts.first
            var old: Decimal?
            if kind == .priceChange, amounts.count >= 2 {
                let marksOldFirst = nearby.lowercased().range(of: "old").map { oldRange in
                    nearby.lowercased().range(of: "new").map { oldRange.lowerBound < $0.lowerBound } ?? false
                } ?? false
                new = marksOldFirst ? amounts[1] : amounts[0]
                old = marksOldFirst ? amounts[0].value : amounts[1].value
            }
            let trial = nearby.lowercased().contains("free trial") || nearby.lowercased().contains("trial")
            events.append(BillingEvent(
                id: events.isEmpty ? id : "\(id)#\(events.count)",
                day: day,
                kind: trial && kind != .canceled && kind != .priceChange ? .trial : kind,
                merchant: service?.name ?? app,
                serviceID: service?.id,
                plan: detail.map { $0.replacing(/\s*\([^)]*\)$/, with: "") },
                amount: new?.value,
                oldAmount: old,
                currency: new?.currency,
                cadence: Self.cadence(in: nearby.lowercased(), subject: "") ?? (kind == .charge ? effective.flatMap { Cadence.nearest(toDays: $0 - day) } : nil),
                effectiveDay: effective,
                provesRecurring: true,
                isSenderVerified: message.isAuthenticated,
                store: .apple,
                subject: subject
            ))
            blockStart = kind == .priceChange ? index + 1 : end
        }
        return events
    }

    /// Where one item's lines stop: at its price, before the next item's title.
    private static func appleItemEnd(_ lines: [String], start: Int, dateLine: Int) -> Int {
        guard lines[start...dateLine].allSatisfy({ money(in: $0).isEmpty }) else { return dateLine + 1 }
        for next in (dateLine + 1)..<max(dateLine + 1, min(lines.count, dateLine + 5)) {
            if appleDateLabels.contains(where: lines[next].lowercased().hasPrefix) { break }
            if money(in: lines[next]).isEmpty == false { return next + 1 }
        }
        return dateLine + 1
    }

    private static let appleDateLabels = ["renews", "renewal date", "expires", "starting", "se renouvelle"]
    private static let appleHeadings: Set<String> = [
        "receipt", "invoice", "app store", "subscriptions", "subscription confirmed", "subscription renewal", "subscription expiring", "subscription price increase", "your subscription is confirmed",
        "apple", "billing and payment", "apps", "apple services"
    ]
}
