import SwiftUI
import TallyCore
import TallyLibrary

/// What it all costs, what is coming, what needs an answer and, on a phone, the
/// whole list. A Mac has the list in the sidebar.
struct HomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var isPermissionUndecided = false
    @State private var search = ""

    /// Once there is something to remind about.
    private var canOfferReminders: Bool {
        store.isSample == false && store.library.settings.reminderDays != nil && store.overview.nextMonth.isEmpty == false
    }

    var body: some View {
        #if os(iOS)
        Page { if search.isEmpty { content } else { PlanSections(search: search) } }
            .searchable(text: $search, prompt: "Search")
            .searchToolbarBehavior(.minimize)
            .refreshable { store.update() }
            .task(id: canOfferReminders) { isPermissionUndecided = await Reminders.isUndecided() }
        #else
        Page { content }.task(id: canOfferReminders) { isPermissionUndecided = await Reminders.isUndecided() }
        #endif
    }

    @ViewBuilder private var content: some View {
        let overview = store.overview
        if store.isSample { SampleNote() }
        if store.isUpdating { Updating() }
        if store.library.plans.contains(where: \.isListed) == false, overview.questions.isEmpty, overview.notices.isEmpty {
            if store.isUpdating == false { NothingFoundYet() }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                Total(overview: overview)
                if overview.nextMonth.isEmpty == false { MonthStrip(due: overview.nextMonth, today: store.today) { navigator.planID = $0 } }
            }
            NeedsAttention(questions: overview.questions, notices: overview.notices, offersReminders: canOfferReminders && isPermissionUndecided) { isPermissionUndecided = false }
            #if os(iOS)
            PlanSections(search: "")
            #endif
            if overview.history.contains(where: { $0.total > 0 }) { PastYear(months: overview.history, currency: overview.currency, leavesOutBills: overview.billCount > 0) }
            if overview.categories.isEmpty == false { Categories(shares: overview.categories, currency: overview.currency) }
        }
    }
}

// MARK: - Total

private struct Total: View {
    let overview: Overview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// With only bills on the list, a big zero says nothing.
    private var isBills: Bool { overview.subscriptionCount == 0 && (overview.billTotals[overview.currency] ?? 0) > 0 }
    private var total: Decimal { isBills ? overview.billTotals[overview.currency] ?? 0 : overview.subscriptions }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Text(total.money(overview.currency)).foregroundStyle(Theme.Colors.ink)) a month")
                .font(Theme.Typography.total)
                .foregroundStyle(Theme.Colors.inkFaint)
                .contentTransition(.numericText(value: total.doubleValue))
                .animation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion), value: total)
                .accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(Theme.Colors.inkSoft).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let year = (total * 12).money(overview.currency, rounded: true)
        if isBills {
            let others = overview.billTotals.filter { [overview] in $0.key != overview.currency && $0.value > 0 }
            let text = "In bills, \(year) a year. No paid subscriptions right now."
            return others.isEmpty ? text : "\(text) Plus \(others.listed) a month in other currencies."
        }
        var text = overview.subscriptionCount == 0 ? "No paid subscriptions right now." : "\(year) a year."
        if overview.billCount > 0 { text += " Bills are another \(overview.billTotals.sum(mainly: overview.currency, rounded: true)) a month." }
        if overview.otherCurrencies.isEmpty == false { text += " Plus \(overview.otherCurrencies.listed) a month in other currencies." }
        return text
    }
}

// MARK: - States

private struct SampleNote: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) { note }
            VStack(alignment: .leading, spacing: 4) { note }
        }
        .padding(.bottom, -20)
    }

    @ViewBuilder private var note: some View {
        Text("This is made-up data.").foregroundStyle(Theme.Colors.inkSoft)
        Button("Use my own") { store.leaveSample() }.buttonStyle(.plain).foregroundStyle(Theme.Colors.coralText)
    }
}

/// Progress for each source being read.
private struct Updating: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            ForEach(store.library.sources.filter { store.activity[$0.id] != nil }) { source in
                let activity = store.activity[source.id]
                ProgressView(value: activity?.fraction) {
                    HStack {
                        Text(source.name).foregroundStyle(Theme.Colors.ink)
                        Spacer()
                        Text(activity?.text ?? "").monospacedDigit().foregroundStyle(Theme.Colors.inkSoft)
                    }
                }
                .progressViewStyle(.linear)
                .tint(Theme.Colors.coral)
            }
        }
    }
}

private struct NothingFoundYet: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.row) {
            Text("No subscriptions found yet").font(Theme.Typography.pageTitle).foregroundStyle(Theme.Colors.ink)
            Text("Your email and your bank each see things the other misses, so connect both for the full picture.")
                .foregroundStyle(Theme.Colors.inkSoft).frame(maxWidth: 440, alignment: .leading)
            ButtonRow {
                Button("Add a source") { navigator.go(to: .sources) }.buttonStyle(.tallyMain)
                Button("Type one in") { navigator.sheet = .newPlan() }.buttonStyle(.tally)
            }
            .padding(.top, 8)
        }
        .padding(.vertical, 40)
    }
}
