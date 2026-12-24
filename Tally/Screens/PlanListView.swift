import SwiftUI
import TallyCore
import TallyLibrary

/// The whole list: what you pay for, your regular bills, and what has ended.
struct PlanListView: View {
    private enum Order: String, CaseIterable {
        case nextCharge = "Next charge", price = "Price", name = "Name"

        /// The stored value stays "Price", so a saved choice still works.
        var title: String { self == .price ? "Cost per month" : rawValue }
    }

    @Environment(LibraryStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("planOrder") private var order = Order.nextCharge
    @State private var search = ""
    @State private var showsDismissed = false

    var body: some View {
        let overview = store.overview
        let groups = groups
        Page {
            if overview.questions.isEmpty == false, search.isEmpty { QuestionPanel(questions: overview.questions) }
            ForEach(groups, id: \.title) { group in
                PageSection(title: group.title) {
                    if let total = group.total { Text("\(total) a month").font(Theme.Typography.money()).foregroundStyle(Theme.Colors.inkSoft) }
                } content: {
                    Rows(items: group.plans, inset: PlanRow.inset) { PlanRow(plan: $0) }
                }
            }
            if groups.isEmpty {
                Text(search.isEmpty ? "Nothing here yet." : "Nothing matches “\(search)”.").foregroundStyle(Theme.Colors.inkSoft)
            }
            if search.isEmpty { dismissed }
        }
        .searchable(text: $search, prompt: "Search")
        .toolbar {
            ToolbarItem {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort by", selection: $order) {
                        ForEach(Order.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                .menuIndicator(.hidden)
                .help("Sort by \(order.title.lowercased())")
            }
        }
    }

    /// A slip of the finger on "No" has to be easy to take back.
    @ViewBuilder
    private var dismissed: some View {
        let plans = store.library.plans.filter { $0.decision == .dismissed }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if plans.isEmpty == false {
            if showsDismissed {
                PageSection(title: "You said no to") {
                    Rows(items: plans, inset: PlanRow.inset) { plan in
                        let isLarge = textSize.isAccessibilitySize
                        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
                        HStack(spacing: 12) {
                            ServiceIcon(plan).saturation(0).opacity(0.6)
                            line {
                                Text(plan.name).foregroundStyle(Theme.Colors.inkSoft).lineLimit(isLarge ? nil : 1)
                                if isLarge == false { Spacer(minLength: 20) }
                                Button("Put back") { store.change { $0.update(plan.id) { $0.decision = .kept } } }.buttonStyle(.plain).foregroundStyle(Theme.Colors.coralText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 9)
                    }
                }
            } else {
                MoreButton(title: "Show \(plans.count) you said no to") { showsDismissed = true }
            }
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
}

struct PlanRow: View {
    let plan: Plan
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize

    /// Where the hairline under a row starts.
    static let inset: CGFloat = 46

    var body: some View {
        let today = store.today
        let status = plan.status(on: today)
        let isLarge = textSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 0))
        Button { navigator.planID = plan.id } label: {
            HStack(spacing: 12) {
                ServiceIcon(plan, size: 34).saturation(status == .ended ? 0 : 1).opacity(status == .ended ? 0.6 : 1)
                line {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(plan.name).font(.body.weight(.medium)).foregroundStyle(status == .ended ? Theme.Colors.inkSoft : Theme.Colors.ink)
                        Text(detail(status: status, today: today)).font(Theme.Typography.detail).foregroundStyle(status == .trial ? Theme.Colors.warning : Theme.Colors.inkSoft)
                    }
                    if isLarge == false { Spacer(minLength: 20) }
                    VStack(alignment: isLarge ? .leading : .trailing, spacing: 1) {
                        if let amount = plan.amount {
                            Text("\(plan.detection?.isVariable == true && plan.edits.amount == nil ? "~" : "")\(amount.money(plan.currency))")
                                .font(Theme.Typography.money()).foregroundStyle(status == .ended ? Theme.Colors.inkSoft : Theme.Colors.ink)
                            Text(plan.cadence.each).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                        } else {
                            Text("Price unknown").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .lineLimit(isLarge ? nil : 1)
            .padding(.vertical, 9)
        }
        .buttonStyle(.row)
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
        case .ending: "Cancelled, yours until \(day.label(relativeTo: today))"
        default: "\(plan.isBill ? "Due" : "Renews") \(day.phrase(relativeTo: today))"
        }
    }
}
