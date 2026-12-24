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
        Page {
            VStack(alignment: .leading, spacing: 20) {
                identity
                price
                if plan.isQuestion(on: today) { isItOne } else { actions }
            }
            // The sentence above already says when it renews or a trial ends.
            let notices = store.overview.notices.filter { $0.planID == plan.id && $0.kind != .trialEnding && $0.kind != .yearlyRenewal }
            if notices.isEmpty == false { Rows(items: notices, inset: NoticeRow.inset) { NoticeRow(notice: $0) } }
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
        // The page starts with the name already.
        .toolbar(removing: .title)
        #if os(iOS)
        // Without this a large title can still draw over the page.
        .toolbarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .navigation) {
                Button("Back to \(navigator.screen.title)", systemImage: "chevron.left") { navigator.planID = nil }.help("Back to \(navigator.screen.title)")
            }
            // With no title to push them, these would crowd the back button.
            ToolbarSpacer(.flexible)
            #endif
            ToolbarItem { Button("Edit") { navigator.sheet = .editPlan(plan.id) } }
        }
    }

    // MARK: Heading

    private var identity: some View {
        HStack(spacing: 16) {
            ServiceIcon(plan, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.name).font(Theme.Typography.pageTitle).foregroundStyle(Theme.Colors.ink).accessibilityAddTraits(.isHeader)
                Text([plan.isBill ? "Regular bill" : nil, plan.category, plan.detection?.plan].compactMap(\.self).filter { $0 != plan.name }.joined(separator: ", "))
                    .foregroundStyle(Theme.Colors.inkSoft)
            }
        }
    }

    private var price: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let amount = plan.amount {
                Text("\(Text(amount.money(plan.currency)).foregroundStyle(status == .ended ? Theme.Colors.inkSoft : Theme.Colors.ink)) \(plan.cadence.each)")
                    .font(Theme.Typography.total).foregroundStyle(Theme.Colors.inkFaint)
            } else {
                Text("Price unknown").font(Theme.Typography.total).foregroundStyle(Theme.Colors.inkFaint)
            }
            Text(sentence).foregroundStyle(status == .trial ? Theme.Colors.warning : Theme.Colors.inkSoft).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// When it charges next and what that adds up to.
    private var sentence: String {
        let other = plan.cadence == .annual ? "\(plan.monthlyAmount.money(plan.currency)) a month" : "\(plan.yearlyAmount.money(plan.currency, rounded: true)) a year"
        guard let next = plan.nextDay(on: today) else {
            let last = plan.detection.map { "Last charged \($0.lastDay.label(relativeTo: today))." }
            return status == .ended ? "Ended. \(last ?? "")" : last ?? ""
        }
        let phrase = next.phrase(relativeTo: today)
        let day = phrase.hasPrefix("on ") ? next.label(relativeTo: today) : "\(next.label(relativeTo: today)), \(phrase)"
        let hasPrice = plan.amount != nil
        switch status {
        case .trial: return "Free until \(day). Then you start paying\(hasPrice ? "" : ", though no email says how much")."
        case .ending: return "Cancelled, yours until \(day).\(hasPrice ? " That saves you \(other)." : "")"
        default:
            let varies = plan.detection?.isVariable == true && plan.edits.amount == nil ? " The amount changes each time." : ""
            return "\(plan.isBill ? "Due" : "Renews") \(day).\(hasPrice ? " That’s \(other)." : " No receipt says what it costs.")\(varies)"
        }
    }

    // MARK: Answers and actions

    private var isItOne: some View {
        let title = VStack(alignment: .leading, spacing: 2) {
            Text("Is this a subscription?").font(.headline).foregroundStyle(Theme.Colors.ink)
            if let reasons = plan.detection?.reasons, reasons.isEmpty == false {
                Text(reasons.map { "\($0)." }.joined(separator: " ")).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
            }
        }
        let answers = ButtonRow {
            Button("Yes") { store.change { $0.update(plan.id) { $0.decision = .kept } } }.buttonStyle(.tallyMain)
            Button("No") {
                navigator.planID = nil
                store.remove(plan.id)
            }
            .buttonStyle(.tally)
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                title
                Spacer(minLength: 8)
                answers.fixedSize()
            }
            VStack(alignment: .leading, spacing: 14) {
                title.fixedSize(horizontal: false, vertical: true)
                answers
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.panel)
        .background(Theme.Colors.panel, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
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
        if entries.isEmpty == false {
            PageSection(title: count == 0 ? "From your email" : count == 1 ? "Paid once" : "Paid \(count) times") {
                if count > 1 { Text(payments.reduce(0) { $0 + ($1.amount ?? 0) }.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(Theme.Colors.ink) }
            } content: {
                if (2...TallyMarks.most).contains(count) { TallyMarks(count: count, height: 26).padding(.vertical, 6) }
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
            Text(entry.day.label(relativeTo: today)).monospacedDigit().foregroundStyle(Theme.Colors.ink).frame(minWidth: 66, alignment: .leading)
            if let title = entry.title { Text(title).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft).truncationMode(.middle).textSelection(.enabled) }
            if isLarge == false { Spacer(minLength: 8) }
            if let amount = entry.amount {
                Text(amount.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(entry.isPayment ? Theme.Colors.ink : Theme.Colors.inkSoft)
            }
        }
        .lineLimit(isLarge ? nil : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 9)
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
