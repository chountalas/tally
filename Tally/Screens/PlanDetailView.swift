import SwiftUI
import TallyCore
import TallyLibrary

/// One subscription: what it costs, when it charges, why Tally thinks so, and
/// every charge and email behind it.
struct PlanDetailView: View {
    let plan: Plan
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL
    @Environment(\.undoManager) private var undo
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsAllCharges = false
    @State private var isCancelling = false

    private var today: Day { store.today }
    private var status: Detection.Status { plan.status(on: today) }

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 20) {
                identity
                price
                if plan.isQuestion(on: today) {
                    question
                } else if let url = plan.manageURL, status != .ended {
                    Button(status == .ending ? "Manage" : "Manage or cancel") { openURL(url) }.buttonStyle(.tallyMain).help("Opens \(url.host() ?? "their site")")
                }
            }
            // The sentence above already says when it renews or a trial ends.
            let notices = store.overview.notices.filter { $0.planID == plan.id && $0.kind != .trialEnding && $0.kind != .yearlyRenewal }
            if notices.isEmpty == false { Rows(items: notices, inset: NoticeRow.inset) { NoticeRow(notice: $0) } }
            paid
            if plan.edits.notes.isEmpty == false {
                PageSection(title: "Notes") { Text(plan.edits.notes).foregroundStyle(Theme.Colors.ink).textSelection(.enabled) }
            }
            history
            if let detection = plan.detection, detection.reasons.isEmpty == false {
                PageSection(title: plan.isQuestion(on: today) ? "What Tally noticed" : "How Tally knows") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(detection.reasons, id: \.self) { Text($0) }
                    }
                    .foregroundStyle(Theme.Colors.inkSoft)
                }
            }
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
            ToolbarItem { more }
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

    private var question: some View {
        let title = Text("Is this a subscription?").font(.headline).foregroundStyle(Theme.Colors.ink)
        let answers = ButtonRow {
            Button("Yes") { store.change { $0.update(plan.id) { $0.decision = .kept } } }.buttonStyle(.tallyMain)
            Button("No") {
                navigator.planID = nil
                store.remove(plan.id, undo: undo)
            }
            .buttonStyle(.tally)
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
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

    private var more: some View {
        Menu("More", systemImage: "ellipsis") {
            if plan.isQuestion(on: today), let url = plan.manageURL { Button("Manage or cancel", systemImage: "arrow.up.right") { openURL(url) } }
            if status == .active || status == .trial {
                Button("I cancelled this", systemImage: "checkmark.circle") { isCancelling = true }
            } else {
                Button("I still have this", systemImage: "arrow.uturn.backward") { store.change { $0.update(plan.id) { $0.resume() } } }
            }
            Button(plan.isBill ? "Move to subscriptions" : "Move to regular bills", systemImage: "arrow.left.arrow.right") {
                store.change { $0.update(plan.id) { $0.edits.isBill = $0.isBill == false } }
            }
            Divider()
            Button(plan.isManual ? "Delete" : "Not a subscription", systemImage: plan.isManual ? "trash" : "xmark.circle", role: .destructive) {
                navigator.planID = nil
                store.remove(plan.id, undo: undo)
            }
        }
        .menuIndicator(.hidden)
        .confirmationDialog("When does \(plan.name) stop?", isPresented: $isCancelling, titleVisibility: .visible) {
            if let next = plan.nextDay(on: today) { Button("At the end of this period, \(next.label(relativeTo: today))") { end(on: next) } }
            Button("It has stopped already") { end(on: today.adding(days: -1)) }
            Button("Never mind", role: .cancel) {}
        } message: {
            Text("Tally keeps watching and warns you if it charges you again.")
        }
    }

    private func end(on day: Day) {
        store.change { $0.update(plan.id) { $0.end(on: day) } }
    }

    // MARK: Paid so far

    @ViewBuilder
    private var paid: some View {
        let charges = store.library.evidence(for: plan).charges
        if charges.count > 1, let first = charges.last?.day {
            let total = charges.reduce(0) { $0 + $1.amount }
            PageSection(title: "Paid \(charges.count) times") {
                Text(total.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(Theme.Colors.ink)
            } content: {
                VStack(alignment: .leading, spacing: 10) {
                    if charges.count <= TallyMarks.most { TallyMarks(count: charges.count, height: 26).padding(.vertical, 4) }
                    Text("Since \(first.date().formatted(.dateTime.month(.wide).year()))").foregroundStyle(Theme.Colors.inkSoft)
                }
            }
        }
    }

    // MARK: Evidence

    private struct Entry: Identifiable {
        let id: String
        let day: Day
        let title: String
        let amount: Decimal?
        let isEmail: Bool
    }

    private var entries: [Entry] {
        let evidence = store.library.evidence(for: plan)
        let charges = evidence.charges.map { Entry(id: $0.id, day: $0.day, title: $0.descriptor, amount: $0.amount, isEmail: false) }
        let mail = evidence.mail.map { Entry(id: $0.id, day: $0.day, title: "Email: \($0.kind.title)", amount: $0.amount, isEmail: true) }
        return (charges + mail).sorted { $0.day > $1.day }
    }

    @ViewBuilder
    private var history: some View {
        let entries = entries
        if entries.isEmpty == false {
            PageSection(title: "Charges and emails") {
                let shown = showsAllCharges || entries.count <= 9 ? entries : Array(entries.prefix(8))
                let isLarge = textSize.isAccessibilitySize
                let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Rows(items: shown) { entry in
                        line {
                            Text(entry.day.label(relativeTo: today)).monospacedDigit().foregroundStyle(Theme.Colors.ink).frame(minWidth: 66, alignment: .leading)
                            Text(entry.title).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft).truncationMode(.middle).textSelection(.enabled)
                            if isLarge == false { Spacer(minLength: 8) }
                            if let amount = entry.amount {
                                Text(amount.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(entry.isEmail ? Theme.Colors.inkSoft : Theme.Colors.ink)
                            }
                        }
                        .lineLimit(isLarge ? nil : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                    }
                    if shown.count < entries.count { MoreButton(title: "Show all \(entries.count)") { showsAllCharges = true } }
                }
            }
        }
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
