import SwiftUI
import TallyCore
import TallyLibrary

/// One subscription: what it costs, when it charges, a way out of it, and every
/// charge and email behind it.
struct PlanDetailView: View {
    let plan: Plan
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsAllCharges = false
    /// They went to the service's own site from here, maybe to cancel.
    @State private var isAway = false
    @State private var question: CancelQuestion?

    private enum CancelQuestion { case whether, when }

    private var today: Day { store.today }
    private var status: Detection.Status { plan.status(on: today) }

    var body: some View {
        FieldPage(field: .of(plan), title: plan.name) {
            identity
            price.padding(.top, 18)
            Group { if plan.isQuestion(on: today) { isItOne } else { actions } }.padding(.top, 22)
        } content: {
            // The sentence above already says when it renews or a trial ends.
            let notices = store.overview.notices.filter { $0.planID == plan.id && $0.kind != .trialEnding && $0.kind != .yearlyRenewal }
            if notices.isEmpty == false { VStack(spacing: 0) { ForEach(notices) { NoticeRow(notice: $0) } } }
            if plan.edits.notes.isEmpty == false {
                PageSection(title: "Notes") { Text(plan.edits.notes).foregroundStyle(Theme.Colors.ink).textSelection(.enabled) }
            }
            history
        }
        .onReturn {
            guard isAway else { return }
            isAway = false
            if status == .active || status == .trial { question = .whether }
        }
        #if os(macOS)
        // Escape goes back.
        .background { Button("Back") { navigator.planID = nil }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        #endif
        .navigationTitle(plan.name)
        #if os(iOS)
        // Without this a large title can still draw over the page.
        .toolbarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .navigation) {
                Button("Back to \(navigator.screen.title)", systemImage: "chevron.left") { navigator.planID = nil }
                    .labelStyle(.iconOnly).buttonStyle(.bar(on: .of(plan))).help("Back to \(navigator.screen.title)")
            }
            .sharedBackgroundVisibility(.hidden)
            // With no title to push them, these would crowd the back button.
            ToolbarSpacer(.flexible)
            #endif
            ToolbarItem { Button("Edit") { navigator.sheet = .editPlan(plan.id) }.buttonStyle(.bar(on: .of(plan))) }.sharedBackgroundVisibility(.hidden)
        }
    }

    // MARK: Heading

    private var identity: some View {
        HStack(spacing: 12) {
            ServiceMark(plan, size: 38).foregroundStyle(Field.of(plan).mark)
            VStack(alignment: .leading, spacing: 0) {
                Text(plan.name).font(Theme.Typography.pageTitle).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                if let kind { Text(kind).font(Theme.Typography.detail.weight(.semibold)) }
            }
        }
    }

    /// Only what the name doesn't say.
    private var kind: String? {
        let words = [plan.isBill ? "Regular bill" : nil, plan.category == "Other" ? nil : plan.category, plan.detection?.plan].compactMap(\.self).filter { $0 != plan.name }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }

    private var price: some View {
        VStack(alignment: .leading, spacing: 8) {
            Headline(plan.amount?.money(plan.currency) ?? "No price", size: Theme.Typography.headline + 4)
            VStack(alignment: .leading, spacing: 1) {
                if let rate { Text(rate) }
                Text(sentence)
            }
            .font(Theme.Typography.lead)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// The same money over the other length of time people think in.
    private var other: String {
        plan.cadence == .annual ? "\(plan.monthlyAmount.money(plan.currency)) a month" : "\(plan.yearlyAmount.money(plan.currency, rounded: true)) a year"
    }

    /// How often the big number is charged.
    private var rate: String? {
        guard plan.amount != nil else { return nil }
        return status == .active || status == .trial ? "\(plan.cadence.each), or \(other)." : "\(plan.cadence.each)."
    }

    /// When it charges next.
    private var sentence: String {
        guard let next = plan.nextDay(on: today) else {
            let last = plan.detection.map { "Last charged \($0.lastDay.label(relativeTo: today))." }
            return status == .ended ? "Ended. \(last ?? "")" : last ?? "Add its next charge in Edit, and Tally reminds you before it."
        }
        let phrase = next.phrase(relativeTo: today)
        let day = phrase.hasPrefix("on ") ? next.label(relativeTo: today) : "\(next.label(relativeTo: today)), \(phrase)"
        let hasPrice = plan.amount != nil
        switch status {
        case .trial: return "Free until \(day). Then you start paying\(hasPrice ? "" : ", though no email says how much")."
        case .ending: return "Cancelled, yours until \(day).\(hasPrice ? " That saves you \(other)." : "")"
        default:
            let varies = plan.detection?.isVariable == true && plan.edits.amount == nil ? " The amount changes each time." : ""
            return "\(plan.isBill ? "Due" : "Renews") \(day).\(hasPrice || plan.isManual ? "" : " No receipt says what it costs.")\(varies)"
        }
    }

    // MARK: Answers and actions

    private var isItOne: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Is this a subscription?").font(Theme.Typography.sectionTitle)
                if let reasons = plan.detection?.reasons, reasons.isEmpty == false {
                    Text(reasons.map { "\($0)." }.joined(separator: " ")).font(Theme.Typography.detail.weight(.semibold))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            ButtonRow {
                Button("Yes") { store.change { $0.update(plan.id) { $0.decision = .kept } } }.buttonStyle(.tallyMain)
                Button("No") {
                    navigator.planID = nil
                    store.remove(plan.id)
                }
                .buttonStyle(.tally)
            }
        }
    }

    private var actions: some View {
        let isRunning = status == .active || status == .trial
        return ButtonRow {
            if status != .ended, let url = plan.manageURL {
                Button(isRunning ? "Manage or cancel" : "Manage") {
                    isAway = true
                    openURL(url)
                }
                .buttonStyle(isRunning ? .tallyMain : .tally)
                .help("Opens \(url.host() ?? "their site")")
            }
            if isRunning {
                Button("I cancelled it") { question = .when }.buttonStyle(.tally)
            } else {
                Button("I still have it") { store.change { $0.update(plan.id) { $0.resume() } } }.buttonStyle(.tally)
            }
        }
        .confirmationDialog(
            question == .whether ? "Did you cancel \(plan.name)?" : "When does \(plan.name) stop?",
            isPresented: Binding { question != nil } set: { if $0 == false { question = nil } }, titleVisibility: .visible, presenting: question
        ) { question in
            if let next = plan.nextDay(on: today) { Button("\(question == .whether ? "Yes, it stops" : "On") \(next.label(relativeTo: today))") { end(on: next, insteadOfChargeAsOf: today) } }
            Button(question == .whether ? "Yes, it has stopped already" : "It has stopped already") { end(on: today.adding(days: -1)) }
            if question == .whether {
                // An iPhone leaves out a cancel button, and a question needs its no.
                #if os(macOS)
                Button("Not yet", role: .cancel) {}
                #else
                Button("Not yet") {}
                #endif
            } else {
                Button("Never mind", role: .cancel) {}
            }
        } message: { _ in
            Text("Tally keeps watching and warns you if it charges you again.")
        }
        // The pop-up is on the system's own ground, where the page's white text would be lost.
        .tint(Theme.Colors.ink)
    }

    private func end(on day: Day, insteadOfChargeAsOf today: Day? = nil) {
        store.change { $0.update(plan.id) { $0.end(on: day, insteadOfChargeAsOf: today) } }
    }

    // MARK: Evidence

    private struct Entry: Identifiable {
        let id: String
        let day: Day
        let title: String?
        let amount: Decimal?
        /// Money that left. Other emails only mention an amount.
        let isPayment: Bool
    }

    /// Every charge and email, newest first. The bank's name for it is said once,
    /// above, unless a charge came in under another one.
    @ViewBuilder
    private var history: some View {
        let evidence = store.library.evidence(for: plan)
        let unbilled = Set(plan.detection?.unbilledIDs ?? [])
        let lines = Dictionary(grouping: evidence.charges, by: \.descriptor).mapValues(\.count)
        let usual = lines.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        let entries = (evidence.charges.map { Entry(id: $0.id, day: $0.day, title: $0.descriptor == usual ? nil : $0.descriptor, amount: $0.amount, isPayment: true) }
            + evidence.mail.map { Entry(id: $0.id, day: $0.day, title: "Email: \($0.kind.title)", amount: $0.amount, isPayment: unbilled.contains($0.id)) })
            .sorted { $0.day > $1.day }
        let payments = entries.filter(\.isPayment)
        let count = payments.count
        if entries.isEmpty {
            Text(store.library.sources.isEmpty ? "Connect your email or bank, and what you pay shows up here." : "No charges or emails for this one yet.").foregroundStyle(Theme.Colors.inkSoft)
        } else {
            PageSection(title: count == 0 ? "From your email" : count == 1 ? "Paid once" : "Paid \(count) times") {
                if count > 1 { Text(payments.reduce(0) { $0 + ($1.amount ?? 0) }.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(Theme.Colors.ink) }
            } content: {
                // An email can leave out how much it was.
                let known = payments.reversed().compactMap { entry in entry.amount.map { (day: entry.day, amount: $0) } }
                if known.count > 1 { PaidStrokes(payments: known, currency: plan.currency, field: .of(plan), varies: plan.detection?.isVariable == true).padding(.vertical, 12) }
                if let usual { Text("On your statement as \(usual)").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft).textSelection(.enabled) }
                let shown = showsAllCharges || entries.count <= 7 ? entries : Array(entries.prefix(6))
                VStack(alignment: .leading, spacing: 6) {
                    Rows(items: shown) { row($0) }
                    if shown.count < entries.count { MoreButton(title: "Show all \(entries.count)") { showsAllCharges = true } }
                }
            }
        }
    }

    private func row(_ entry: Entry) -> some View {
        let isLarge = textSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        return line {
            Text(entry.day.label(relativeTo: today)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.Colors.ink).frame(minWidth: 72, alignment: .leading)
            if let title = entry.title { Text(title).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft).truncationMode(.middle).textSelection(.enabled) }
            if isLarge == false { Spacer(minLength: 8) }
            if let amount = entry.amount {
                Text(amount.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(entry.isPayment ? Theme.Colors.ink : Theme.Colors.inkSoft)
            }
        }
        .lineLimit(isLarge ? nil : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }
}

/// The latest payments, each a stroke as tall as what it took. Those at an older
/// price are fainter, so a rise stands out.
private struct PaidStrokes: View {
    let payments: [(day: Day, amount: Decimal)]
    let currency: String
    let field: Field
    /// A power bill has no older price, only other amounts.
    let varies: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    #if os(macOS)
    private static let most = 24
    #else
    private static let most = 13
    #endif
    private static let tallest: CGFloat = 84

    var body: some View {
        let shown = Array(payments.suffix(Self.most))
        let highest = max(shown.map(\.amount.doubleValue).max() ?? 1, 0.01)
        let latest = shown.last?.amount
        // Where the price changed, if it only did so once or twice and the prices don't run into each other.
        let changes = shown.indices.filter { $0 == 0 || shown[$0].amount != shown[$0 - 1].amount }
        let showsPrices = (2...3).contains(changes.count) && zip(changes, changes.dropFirst()).allSatisfy { $1 - $0 > (shown.count < 8 ? 1 : 3) }
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(shown.indices, id: \.self) { index in
                let payment = shown[index]
                VStack(spacing: 8) {
                    Capsule()
                        .fill(field.onPage)
                        .opacity(varies || payment.amount == latest ? 1 : 0.35)
                        .frame(width: 14, height: isDrawn ? max(14, Self.tallest * payment.amount.doubleValue / highest) : 14)
                        // The outer two stay inside the page.
                        .overlay(alignment: index == 0 ? .topLeading : index == shown.count - 1 ? .topTrailing : .top) {
                            if showsPrices, changes.contains(index) {
                                Text(payment.amount.money(currency)).font(Theme.Typography.strokeLabel.monospacedDigit()).foregroundStyle(Theme.Colors.ink).fixedSize().offset(y: -22)
                            }
                        }
                        .animation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth.delay(0.2 * Double(index) / Double(shown.count)), reduceMotion: reduceMotion), value: isDrawn)
                    Text(payment.day.date().formatted(.dateTime.month(.narrow))).font(Theme.Typography.strokeLabel.weight(.bold)).foregroundStyle(Theme.Colors.inkSoft)
                }
                // A few stay together. A year of them fills the page.
                .frame(maxWidth: shown.count < 8 ? 52 : .infinity)
            }
        }
        .frame(height: Self.tallest + 24, alignment: .bottom)
        .padding(.top, showsPrices ? 22 : 0)
        .padding(.horizontal, -4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
        .onAppear { isDrawn = true }
    }
}

private extension BillingEvent.Kind {
    var title: String {
        switch self {
        case .charge: "receipt"
        case .started: "you signed up"
        case .trial: "free trial"
        case .trialEnded: "trial over"
        case .renewalNotice: "renewal notice"
        case .priceChange: "price change"
        case .paymentFailed: "payment failed"
        case .canceled: "cancelled"
        }
    }
}
