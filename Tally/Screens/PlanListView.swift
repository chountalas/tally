import SwiftUI
import TallyCore
import TallyLibrary

/// The whole list: what you pay for, your regular bills, and what has ended.
struct PlanListView: View {
    private enum Order: String, CaseIterable {
        case nextCharge = "Next charge", price = "Price", name = "Name"
    }

    @Environment(LibraryStore.self) private var store
    @AppStorage("planOrder") private var order = Order.nextCharge
    @State private var search = ""
    @State private var showsDismissed = false

    var body: some View {
        let overview = store.overview
        OldPage(title: "Subscriptions", detail: Text("\(overview.subscriptionCount) active, \(overview.subscriptionTotals.sum(mainly: overview.currency)) a month")) {
            tools
        } content: {
            let groups = groups
            if overview.questions.isEmpty == false, search.isEmpty { QuestionPanel(questions: overview.questions) }
            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        GroupLabel(group.title)
                        Spacer()
                        if let total = group.total {
                            Text("\(total) a month").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary).padding(.trailing, 4)
                        }
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(group.plans) { plan in
                            PlanRow(plan: plan)
                            if plan.id != group.plans.last?.id { RowDivider(inset: 74) }
                        }
                    }
                    .listCard()
                }
            }
            if groups.isEmpty { empty }
            if search.isEmpty { dismissed }
        }
    }

    /// A slip of the finger on "No" has to be easy to take back.
    @ViewBuilder
    private var dismissed: some View {
        let plans = store.library.plans.filter { $0.decision == .dismissed }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if plans.isEmpty == false {
            VStack(alignment: .leading, spacing: 10) {
                LinkButton(title: showsDismissed ? "Hide what you said no to" : "Show \(plans.count) you said no to", systemImage: showsDismissed ? "chevron.up" : "chevron.down") { showsDismissed.toggle() }
                if showsDismissed {
                    LazyVStack(spacing: 0) {
                        ForEach(plans) { plan in
                            HStack(spacing: 14) {
                                ServiceTile(plan, size: 34).saturation(0).opacity(0.6)
                                Text(plan.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                                Spacer(minLength: 8)
                                LinkButton(title: "Put back", systemImage: "arrow.uturn.backward") { store.change { $0.update(plan.id) { $0.decision = .kept } } }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            if plan.id != plans.last?.id { RowDivider(inset: 66) }
                        }
                    }
                    .listCard()
                }
            }
        }
    }

    private var tools: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary)
                TextField("Search", text: $search).textFieldStyle(.plain).font(.system(size: 13.5)).frame(width: 130)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Theme.Colors.bgCard, in: .capsule)
            .overlay { Capsule().strokeBorder(Theme.Colors.borderStrong, lineWidth: 0.5) }
            Menu {
                Picker("Sort by", selection: $order) {
                    ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary).frame(width: 32, height: 32)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sort by \(order.rawValue.lowercased())")
            .accessibilityLabel("Sort")
        }
    }

    private var groups: [(title: String, plans: [Plan], total: String?)] {
        let today = store.today
        let listed = store.library.plans.filter { plan in
            plan.isListed && (search.isEmpty || plan.name.localizedStandardContains(search) || plan.category.localizedStandardContains(search))
        }
        let current = sorted(listed.filter { $0.status(on: today) != .ended })
        let ended = listed.filter { $0.status(on: today) == .ended }.sorted { ($0.detection?.lastDay ?? $0.added) > ($1.detection?.lastDay ?? $1.added) }
        let overview = store.overview
        let isWhole = search.isEmpty
        return [
            (title: "You’re paying for", plans: current.filter { $0.isBill == false }, total: isWhole ? overview.subscriptionTotals.sum(mainly: overview.currency) : nil),
            (title: "Regular bills", plans: current.filter(\.isBill), total: isWhole ? overview.billTotals.sum(mainly: overview.currency) : nil),
            (title: "Ended", plans: ended, total: nil)
        ].filter { $0.plans.isEmpty == false }
    }

    private func sorted(_ plans: [Plan]) -> [Plan] {
        let today = store.today
        return switch order {
        case .nextCharge: plans.sorted { ($0.nextDay(on: today)?.number ?? .max, $0.name) < ($1.nextDay(on: today)?.number ?? .max, $1.name) }
        case .price: plans.sorted { ($0.monthlyAmount, $1.name) > ($1.monthlyAmount, $0.name) }
        case .name: plans.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private var empty: some View {
        Text(search.isEmpty ? "Nothing here yet." : "Nothing matches “\(search)”.")
            .font(.system(size: 14.5, weight: .medium))
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
    }
}

struct PlanRow: View {
    let plan: Plan
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var width
    @State private var isHovered = false

    /// A phone has room for the date or the category, not both.
    private var isCompact: Bool { width == .compact }

    var body: some View {
        let today = store.today
        let status = plan.status(on: today)
        Button { navigator.planID = plan.id } label: {
            HStack(spacing: 14) {
                ServiceTile(plan, size: 42).saturation(status == .ended ? 0 : 1).opacity(status == .ended ? 0.6 : 1)
                VStack(alignment: .leading, spacing: 3) {
                    let name = Text(plan.name).font(.system(size: 15, weight: .bold)).foregroundStyle(status == .ended ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            name
                            if status == .trial { TallyBadge(text: "Trial", kind: .priceUp) }
                            if status == .ending { TallyBadge(text: "Cancelled", kind: .ended) }
                        }
                        name
                    }
                    Text(detail(status: status, today: today)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                price(status: status)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary).opacity(isHovered ? 1 : 0.35)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(isHovered ? Theme.Colors.accent.opacity(0.05) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Edit") { navigator.sheet = .editPlan(plan.id) }
            if let url = plan.manageURL { Link("Manage or cancel", destination: url) }
            Button(plan.isManual ? "Delete" : "Not a subscription", role: .destructive) { store.change { $0.remove(plan.id) } }
        }
    }

    private func detail(status: Detection.Status, today: Day) -> String {
        guard let day = plan.nextDay(on: today) else {
            return status == .ended ? "Last charged \(plan.detection?.lastDay.label(relativeTo: today) ?? "a while ago")" : plan.category
        }
        return switch status {
        case .trial: "Trial ends \(day.phrase(relativeTo: today))"
        case .ending: "Yours until \(day.label(relativeTo: today))"
        default: isCompact ? "\(plan.isBill ? "Due" : "Renews") \(day.phrase(relativeTo: today))"
            : "\(plan.category) · \(plan.isBill ? "due" : "renews") \(day.phrase(relativeTo: today))"
        }
    }

    @ViewBuilder
    private func price(status: Detection.Status) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let amount = plan.amount {
                Text("\(plan.detection?.isVariable == true && plan.edits.amount == nil ? "~" : "")\(amount.money(plan.currency))")
                    .font(Theme.Typography.rounded(16)).foregroundStyle(status == .ended ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                Text(plan.cadence == .monthly || status == .ended || isCompact ? plan.cadence.each : "\(plan.cadence.each) · \(plan.monthlyAmount.money(plan.currency)) a month")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.Colors.textTertiary)
            } else {
                Text("Price unknown").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .lineLimit(1)
    }
}
