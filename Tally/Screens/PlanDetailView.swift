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
    @Environment(\.horizontalSizeClass) private var width
    @State private var showsAllCharges = false
    @State private var isCancelling = false

    private var today: Day { store.today }
    private var status: Detection.Status { plan.status(on: today) }

    var body: some View {
        OldPage(title: nil) {
            #if os(macOS)
            Button { navigator.planID = nil } label: {
                Label("Back", systemImage: "chevron.left").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            #endif
            heading
            if plan.isQuestion(on: today) { answerBar }
            facts
            ForEach(store.overview.notices.filter { $0.planID == plan.id }) { NoticeRow(notice: $0).padding(.horizontal, 18).listCard() }
            if plan.edits.notes.isEmpty == false { notes }
            history
            if let detection = plan.detection, detection.reasons.isEmpty == false { reasons(detection) }
        }
    }

    // MARK: Heading

    private var heading: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                identity
                Spacer(minLength: 12)
                actions
            }
            VStack(alignment: .leading, spacing: 18) {
                identity
                actions
            }
        }
    }

    private var identity: some View {
        HStack(spacing: 18) {
            ServiceTile(plan, size: 68)
            VStack(alignment: .leading, spacing: 6) {
                Text(plan.name).font(Theme.Typography.rounded(32)).kerning(-0.6).foregroundStyle(Theme.Colors.textPrimary).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 9) {
                    statusBadge
                    Text([plan.category, plan.detection?.plan].compactMap(\.self).filter { $0 != plan.name }.joined(separator: " · "))
                        .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if plan.isQuestion(on: today) { TallyBadge(text: "Not sure yet", kind: .soon) } else { settledBadge }
    }

    @ViewBuilder
    private var settledBadge: some View {
        switch status {
        case .active: TallyBadge(text: plan.isBill ? "Regular bill" : "Active", kind: .active)
        case .trial: TallyBadge(text: "Free trial", kind: .priceUp)
        case .ending: TallyBadge(text: "Cancelled", kind: .ended)
        case .ended: TallyBadge(text: "Ended", kind: .ended)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if let url = plan.manageURL, status != .ended {
                TallyActionButton(title: status == .ending ? "Manage" : "Manage or cancel", systemImage: "arrow.up.right", kind: .primary) { openURL(url) }
            }
            TallyActionButton(title: "Edit", systemImage: "slider.horizontal.3") { navigator.sheet = .editPlan(plan.id) }
            Menu {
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
                    store.change { $0.remove(plan.id) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.Colors.bgCard, in: .circle)
                    .overlay { Circle().strokeBorder(Theme.Colors.borderStrong, lineWidth: 0.5) }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("More")
            .confirmationDialog("When does \(plan.name) stop?", isPresented: $isCancelling, titleVisibility: .visible) {
                if let next = plan.nextDay(on: today) { Button("At the end of this period, \(next.label(relativeTo: today))") { end(on: next) } }
                Button("It has stopped already") { end(on: today.adding(days: -1)) }
                Button("Never mind", role: .cancel) {}
            } message: {
                Text("Tally keeps watching and warns you if it charges you again.")
            }
        }
        .fixedSize()
    }

    private func end(on day: Day) {
        store.change { $0.update(plan.id) { $0.end(on: day) } }
    }

    private var answerBar: some View {
        HStack(spacing: 10) {
            Text("Is this a subscription?").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
            Spacer()
            TallyActionButton(title: "No") {
                navigator.planID = nil
                store.change { $0.update(plan.id) { $0.decision = .dismissed } }
            }
            TallyActionButton(title: "Yes", kind: .primary) { store.change { $0.update(plan.id) { $0.decision = .kept } } }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .background(Theme.Colors.accentSoft, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    // MARK: Facts

    private var facts: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
            Fact(label: status == .trial ? "After the trial" : status == .ended ? "Used to cost" : "Price", value: plan.amount?.money(plan.currency) ?? "Unknown", detail: priceDetail)
            if status != .ended {
                Fact(label: status == .ending ? "Saved per year" : "Cost per year", value: plan.amount == nil ? "Unknown" : plan.yearlyAmount.money(plan.currency, rounded: true),
                     detail: plan.cadence == .monthly || plan.amount == nil ? nil : "\(plan.monthlyAmount.money(plan.currency)) a month")
            }
            if let next = plan.nextDay(on: today) {
                Fact(label: status == .ending ? "Yours until" : status == .trial ? "Trial ends" : "Next charge", value: next.label(relativeTo: today), detail: next.phrase(relativeTo: today).startsWithOn ? nil : next.phrase(relativeTo: today).capitalizedFirst)
            } else if let last = plan.detection?.lastDay {
                Fact(label: "Last charge", value: last.label(relativeTo: today), detail: nil)
            }
            if spent.total > 0, spent.count > 1 {
                Fact(label: "Paid so far", value: spent.total.money(plan.currency, rounded: true), detail: "\(spent.count) charges since \(spent.since.date().formatted(.dateTime.month(.abbreviated).year()))")
            }
        }
    }

    private var priceDetail: String? {
        guard plan.amount != nil else { return "No receipt has stated it" }
        guard plan.detection?.isVariable == true, plan.edits.amount == nil else { return plan.cadence.title }
        return "\(plan.cadence.title), changes each time"
    }

    private var spent: (total: Decimal, count: Int, since: Day) {
        let charges = store.library.evidence(for: plan).charges
        return (charges.reduce(0) { $0 + $1.amount }, charges.count, charges.last?.day ?? today)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupLabel("Your notes")
            Text(plan.edits.notes).font(.system(size: 14)).foregroundStyle(Theme.Colors.textPrimary).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(18).listCard()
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
        let mail = evidence.mail.map { Entry(id: $0.id, day: $0.day, title: $0.kind.title, amount: $0.amount, isEmail: true) }
        return (charges + mail).sorted { $0.day > $1.day }
    }

    @ViewBuilder
    private var history: some View {
        let entries = entries
        if entries.isEmpty == false {
            VStack(alignment: .leading, spacing: 10) {
                GroupLabel("Charges and emails")
                LazyVStack(spacing: 0) {
                    let shown = showsAllCharges ? entries : Array(entries.prefix(8))
                    ForEach(shown) { entry in
                        HStack(spacing: 12) {
                            Image(systemName: entry.isEmail ? "envelope" : "creditcard").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.Colors.textTertiary).frame(width: 20)
                            Text(entry.day.label(relativeTo: today)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.Colors.textPrimary).frame(width: width == .compact ? 88 : 104, alignment: .leading)
                            Text(entry.title).font(.system(size: 13)).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1).truncationMode(width == .compact ? .tail : .middle).textSelection(.enabled)
                            Spacer(minLength: 8)
                            if let amount = entry.amount {
                                Text(amount.money(plan.currency)).font(Theme.Typography.rounded(14, .bold)).foregroundStyle(entry.isEmail ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        if entry.id != shown.last?.id { RowDivider(inset: 50) }
                    }
                }
                .listCard()
                if entries.count > 8 {
                    LinkButton(title: showsAllCharges ? "Show fewer" : "Show all \(entries.count)", systemImage: showsAllCharges ? "chevron.up" : "chevron.down") { showsAllCharges.toggle() }
                }
            }
        }
    }

    private func reasons(_ detection: Detection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupLabel(plan.isQuestion(on: today) ? "What Tally noticed" : "How Tally knows")
            VStack(alignment: .leading, spacing: 9) {
                ForEach(detection.reasons, id: \.self) { reason in
                    Label { Text(reason).foregroundStyle(Theme.Colors.textPrimary) } icon: { Image(systemName: "checkmark").foregroundStyle(Theme.Colors.positive) }
                        .font(.system(size: 13.5, weight: .medium))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .listCard()
        }
    }
}

private extension String {
    var startsWithOn: Bool { hasPrefix("on ") }
}

private struct Fact: View {
    let label: String
    let value: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary)
            Text(value).font(Theme.Typography.rounded(24)).foregroundStyle(Theme.Colors.textPrimary).minimumScaleFactor(0.6)
            Text(detail ?? " ").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary).minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .listCard()
        .accessibilityElement(children: .combine)
    }
}

private extension BillingEvent.Kind {
    var title: String {
        switch self {
        case .charge: "Receipt"
        case .started: "Sign-up confirmation"
        case .trial: "Free trial"
        case .trialEnded: "Trial over"
        case .renewalNotice: "Renewal notice"
        case .priceChange: "Price change"
        case .paymentFailed: "Failed payment"
        case .canceled: "Cancellation"
        }
    }
}
