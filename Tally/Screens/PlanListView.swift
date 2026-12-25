import SwiftUI
import TallyCore
import TallyLibrary

enum PlanOrder: String, CaseIterable {
    case nextCharge = "Next charge", price = "Price", name = "Name", category = "Category"
}

/// The list in its parts: what you pay for, your bills, what has ended and, in
/// a search, what Tally is still asking about.
struct PlanGroups {
    /// Subscriptions of one kind and what they cost a month together.
    struct Category: Identifiable {
        var id: String { name }
        let name: String
        /// Nothing for one subscription, whose price says it already, or when none takes money now.
        let monthly: String?
        let plans: [Plan]
    }

    let subscriptions, bills, ended, unsure: [Plan]
    /// The same subscriptions, when the list is sorted by category. The dearest first.
    let categories: [Category]

    var isEmpty: Bool { subscriptions.isEmpty && bills.isEmpty && ended.isEmpty && unsure.isEmpty }

    @MainActor
    init(_ store: LibraryStore, matching search: String, by order: PlanOrder) {
        let today = store.today
        let matching = store.library.plans.filter { plan in
            search.isEmpty || plan.name.localizedStandardContains(search) || plan.category.localizedStandardContains(search)
        }
        let listed = matching.filter(\.isListed)
        unsure = search.isEmpty ? [] : matching.filter { $0.isQuestion(on: today) }
        let current = listed.filter { $0.status(on: today) != .ended }.sorted { one, other in
            switch order {
            case .nextCharge: (one.nextDay(on: today)?.number ?? .max, one.name) < (other.nextDay(on: today)?.number ?? .max, other.name)
            case .price, .category: (one.monthlyAmount, other.name) > (other.monthlyAmount, one.name)
            case .name: one.name.localizedStandardCompare(other.name) == .orderedAscending
            }
        }
        subscriptions = current.filter { $0.isBill == false }
        bills = current.filter(\.isBill)
        let currency = store.overview.currency
        categories = order != .category ? [] : Dictionary(grouping: subscriptions, by: \.category)
            .map { name, plans in (name, plans, Dictionary(plans.map { ($0.currency, $0.isRunning(on: today) ? $0.monthlyAmount : 0) }, uniquingKeysWith: +)) }
            .sorted { ($0.2[currency] ?? 0, $1.0) > ($1.2[currency] ?? 0, $0.0) }
            .map { Category(name: $0.0, monthly: $0.1.count > 1 && $0.2.contains { $0.value > 0 } ? $0.2.sum(mainly: currency) : nil, plans: $0.1) }
        ended = listed.filter { $0.status(on: today) == .ended }.sorted { ($0.detection?.lastDay ?? $0.added) > ($1.detection?.lastDay ?? $1.added) }
    }
}

private extension Cadence {
    /// "/yr". Most are monthly, so those go without saying.
    var short: String {
        switch self {
        case .weekly: "/wk"
        case .biweekly: "/2 wk"
        case .fourWeeks: "/4 wk"
        case .monthly: ""
        case .bimonthly: "/2 mo"
        case .quarterly: "/3 mo"
        case .semiannual: "/6 mo"
        case .annual: "/yr"
        }
    }
}

private struct SortPicker: View {
    @Binding var order: PlanOrder

    var body: some View {
        Picker("Sort by", selection: $order) { ForEach(PlanOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
    }
}

/// What can be done to a subscription without opening it.
private struct PlanMenu: View {
    let plan: Plan
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button("Edit") { navigator.sheet = .editPlan(plan.id) }
        if let url = plan.manageURL { Link("Manage or cancel", destination: url) }
        Button(plan.isManual ? "Delete" : "Not a subscription", role: .destructive) {
            if navigator.planID == plan.id { navigator.planID = nil }
            store.remove(plan.id)
        }
    }
}

private struct NoMatch: View {
    let search: String
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.row) {
            Text("Nothing matches “\(search)”.").foregroundStyle(Theme.Colors.inkSoft)
            Button("Add it") { navigator.sheet = .newPlan(named: search) }.buttonStyle(.tally)
        }
    }
}

#if os(macOS)
// MARK: - Mac

/// Small text in the sidebar. The system's own second colour is too faint on its fill, and any other wouldn't turn white on a selected row.
private let quiet: some ShapeStyle = HierarchicalShapeStyle.primary.opacity(0.65)

/// The screens, then every subscription.
struct Sidebar: View {
    private enum Place: Hashable { case screen(Screen), plan(UUID) }

    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @AppStorage("planOrder") private var order = PlanOrder.nextCharge
    @AppStorage("showsEnded") private var showsEnded = false
    @State private var search = ""
    let isSearching: FocusState<Bool>.Binding

    private var place: Binding<Place?> {
        Binding { navigator.planID.map(Place.plan) ?? .screen(navigator.screen) } set: { place in
            switch place {
            case let .screen(screen): navigator.go(to: screen)
            case let .plan(id): navigator.planID = id
            case nil: break
            }
        }
    }

    var body: some View {
        let groups = PlanGroups(store, matching: search, by: order)
        List(selection: place) {
            if search.isEmpty {
                ForEach(Screen.main) { screen in
                    Label(screen.title, systemImage: screen.icon).fontWeight(.semibold).tag(Place.screen(screen))
                }
            }
            if groups.subscriptions.isEmpty == false {
                Section {
                    sortable("Subscriptions")
                    if groups.categories.isEmpty { rows(groups.subscriptions) }
                }
            }
            ForEach(groups.categories) { category in
                Section { rows(category.plans) } header: {
                    HStack {
                        Text(category.name)
                        Spacer()
                        // In line with the prices: a header reaches further right than a row.
                        if let monthly = category.monthly { Text("\(monthly)/mo").monospacedDigit().padding(.trailing, 14) }
                    }
                    .foregroundStyle(quiet)
                }
            }
            if groups.bills.isEmpty == false {
                if groups.subscriptions.isEmpty {
                    Section {
                        sortable("Bills")
                        rows(groups.bills)
                    }
                } else {
                    Section { rows(groups.bills) } header: { Text("Bills").foregroundStyle(quiet) }
                }
            }
            if groups.ended.isEmpty == false {
                Section(isExpanded: Binding { showsEnded || search.isEmpty == false } set: { showsEnded = $0 }) { rows(groups.ended) } header: {
                    Text("Ended").foregroundStyle(quiet)
                }
            }
            if groups.unsure.isEmpty == false { Section { rows(groups.unsure) } header: { Text("Tally isn’t sure about").foregroundStyle(quiet) } }
            if groups.isEmpty, search.isEmpty == false { NoMatch(search: search).selectionDisabled() }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search")
        .searchFocused(isSearching)
    }

    /// The first section's title carries the sort menu for the whole list. It is
    /// a row, because pressing a menu in a real section title folds the section.
    private func sortable(_ title: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.bold)).foregroundStyle(quiet).accessibilityAddTraits(.isHeader)
            Spacer()
            Menu("Sort", systemImage: "arrow.up.arrow.down") { SortPicker(order: $order).pickerStyle(.inline) }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .tint(Theme.Colors.inkSoft)
                .fixedSize()
                .help("Sort by \(order.rawValue.lowercased())")
        }
        .selectionDisabled()
    }

    private func rows(_ plans: [Plan]) -> some View {
        ForEach(plans) { plan in
            SidebarRow(plan: plan, status: plan.status(on: store.today)).tag(Place.plan(plan.id)).contextMenu { PlanMenu(plan: plan) }
        }
    }
}

/// Its colours are the system's, which turn white on the selected row.
private struct SidebarRow: View {
    let plan: Plan
    let status: Detection.Status

    var body: some View {
        HStack(spacing: 10) {
            ServiceIcon(plan, size: 26).saturation(status == .ended ? 0 : 1).opacity(status == .ended ? 0.6 : 1)
            Text(plan.name).fontWeight(.semibold).foregroundStyle(.primary.opacity(status == .ended ? 0.65 : 1)).lineLimit(1)
            Spacer(minLength: 4)
            Text(note).fontWeight(.semibold).monospacedDigit().foregroundStyle(quiet).lineLimit(1).layoutPriority(1)
        }
        .padding(.vertical, 3)
        .help(plan.name)
        .accessibilityElement(children: .combine)
    }

    private var note: String {
        switch status {
        case .trial: "Trial"
        case .ending: "Ending"
        case .ended: ""
        default: plan.amount.map { $0.money(plan.currency) + plan.cadence.short } ?? ""
        }
    }
}
#else
// MARK: - iPhone

/// The list on the main screen, or only what matches a search.
struct PlanSections: View {
    let search: String
    @Environment(LibraryStore.self) private var store
    @AppStorage("planOrder") private var order = PlanOrder.nextCharge
    @AppStorage("showsEnded") private var showsEnded = false

    var body: some View {
        let groups = PlanGroups(store, matching: search, by: order)
        if groups.subscriptions.isEmpty == false {
            PageSection(title: "You’re paying for") { sort } content: {
                if groups.categories.isEmpty { rows(groups.subscriptions) }
                ForEach(groups.categories) { category in
                    HStack(alignment: .firstTextBaseline) {
                        Text(category.name).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        if let monthly = category.monthly { Text("\(monthly) a month") }
                    }
                    .font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(Theme.Colors.inkSoft)
                    .padding(.top, category.id == groups.categories.first?.id ? 0 : 16)
                    rows(category.plans)
                }
            }
        }
        if groups.bills.isEmpty == false { section("Bills", groups.bills) { if groups.subscriptions.isEmpty { sort } } }
        if groups.ended.isEmpty == false {
            section("Ended", showsEnded || search.isEmpty == false ? groups.ended : []) {
                if search.isEmpty { Button(showsEnded ? "Hide" : "Show \(groups.ended.count)") { showsEnded.toggle() }.foregroundStyle(Theme.Colors.coralText) }
            }
        }
        if groups.unsure.isEmpty == false { section("Tally isn’t sure about", groups.unsure) {} }
        if groups.isEmpty, search.isEmpty == false { NoMatch(search: search) }
    }

    private var sort: some View { SortPicker(order: $order).pickerStyle(.menu).labelsHidden().padding(.trailing, -12) }

    private func section(_ title: String, _ plans: [Plan], @ViewBuilder trailing: () -> some View) -> some View {
        PageSection(title: title, trailing: trailing) { rows(plans) }
    }

    private func rows(_ plans: [Plan]) -> some View {
        VStack(spacing: 0) { ForEach(plans) { PlanRow(plan: $0) } }
    }
}

private struct PlanRow: View {
    let plan: Plan
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let today = store.today
        let status = plan.status(on: today)
        let isLarge = textSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 0))
        Button { navigator.open(plan, from: "row-\(plan.id)") } label: {
            HStack(spacing: 14) {
                ServiceIcon(plan, size: 46).growsIntoPage("row-\(plan.id)", corner: ServiceIcon.corner(46)).saturation(status == .ended ? 0 : 1).opacity(status == .ended ? 0.6 : 1)
                line {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(plan.name).font(Theme.Typography.rowTitle).foregroundStyle(status == .ended ? Theme.Colors.inkSoft : Theme.Colors.ink)
                        Text(detail(status: status, today: today)).font(Theme.Typography.detail).foregroundStyle(status == .trial ? Theme.Colors.warning : Theme.Colors.inkSoft)
                    }
                    if isLarge == false { Spacer(minLength: 20) }
                    if let amount = plan.amount {
                        let isRough = plan.detection?.isVariable == true && plan.edits.amount == nil
                        Text("\(isRough ? "~" : "")\(amount.money(plan.currency))\(Text(plan.cadence.short).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft))")
                            .font(Theme.Typography.money()).foregroundStyle(status == .ended ? Theme.Colors.inkSoft : Theme.Colors.ink)
                            .accessibilityLabel("\(amount.money(plan.currency)) \(plan.cadence.each)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .lineLimit(isLarge ? nil : 1)
            .padding(.vertical, 9)
        }
        .buttonStyle(.row)
        .contextMenu { PlanMenu(plan: plan) }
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
#endif
