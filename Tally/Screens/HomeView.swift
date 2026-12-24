import SwiftUI
import TallyCore
import TallyLibrary

/// What it all costs, what needs an answer, and what is coming.
struct HomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var isPermissionUndecided = false

    /// Once there is something to remind about.
    private var canOfferReminders: Bool {
        store.isSample == false && store.library.settings.reminderDays != nil && store.overview.nextMonth.isEmpty == false
    }

    var body: some View {
        let overview = store.overview
        OldPage(title: nil) {
            if store.isSample { SampleBanner() }
            if store.isUpdating { UpdatingCard() }

            if store.library.plans.contains(where: \.isListed) == false, overview.questions.isEmpty, overview.notices.isEmpty {
                if store.isUpdating == false { NothingFoundYet() }
            } else {
                Hero(overview: overview)
                if overview.questions.isEmpty == false { QuestionDeck(questions: overview.questions) }
                NoticeList(notices: overview.notices)
                if canOfferReminders, isPermissionUndecided { ReminderNudge { isPermissionUndecided = false } }
                if overview.nextMonth.isEmpty == false { ComingUp(due: overview.nextMonth, currency: overview.currency) }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Theme.Spacing.gap) { charts(overview, sideBySide: true) }
                    VStack(spacing: Theme.Spacing.gap) { charts(overview, sideBySide: false) }
                }
            }
        }
        .task(id: canOfferReminders) { isPermissionUndecided = await Reminders.isUndecided() }
    }

    @ViewBuilder
    private func charts(_ overview: Overview, sideBySide: Bool) -> some View {
        if overview.history.contains(where: { $0.total > 0 }) {
            HistoryChart(months: overview.history, currency: overview.currency).frame(minWidth: sideBySide ? 340 : nil, maxWidth: .infinity)
        }
        if overview.categories.isEmpty == false {
            CategoryChart(shares: overview.categories, currency: overview.currency).frame(minWidth: sideBySide ? 260 : nil, maxWidth: .infinity)
        }
    }
}

// MARK: - Total

private struct Hero: View {
    let overview: Overview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Decimal = 0

    /// With only bills on the list, a big zero says nothing.
    private var isBills: Bool { overview.subscriptionCount == 0 && (overview.billTotals[overview.currency] ?? 0) > 0 }
    private var total: Decimal { isBills ? overview.billTotals[overview.currency] ?? 0 : overview.subscriptions }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(isBills ? "Your regular bills cost" : "Your subscriptions cost").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(styled(shown))
                    .kerning(-1.5)
                    .contentTransition(.numericText(value: shown.doubleValue))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("a month").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            detail.font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .onAppear { withAnimation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion)) { shown = total } }
        .onChange(of: total) { _, new in withAnimation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion)) { shown = new } }
    }

    /// Big whole number, small cents, whatever order the currency puts them in.
    private func styled(_ amount: Decimal) -> AttributedString {
        var text = amount.formatted(.currency(code: overview.currency).attributed)
        text.font = Theme.Typography.rounded(76)
        for run in text.runs where run.numberPart == .fraction || run.numberSymbol == .decimalSeparator {
            text[run.range].font = Theme.Typography.rounded(38)
            text[run.range].foregroundColor = Theme.Colors.textTertiary
        }
        return text
    }

    private var detail: Text {
        let year = Text((total * 12).money(overview.currency, rounded: true)).foregroundStyle(Theme.Colors.textPrimary).bold()
        if isBills {
            let others = overview.billTotals.filter { [overview] in $0.key != overview.currency && $0.value > 0 }
            let text = Text("That’s \(year) a year across \(overview.billCount) \(overview.billCount == 1 ? "bill" : "bills"). No paid subscriptions right now.")
            return others.isEmpty ? text : Text("\(text) Plus \(others.listed) a month in other currencies.")
        }
        var text = overview.subscriptionCount == 0
            ? Text("No paid subscriptions right now.")
            : Text("That’s \(year) a year across \(overview.subscriptionCount) \(overview.subscriptionCount == 1 ? "subscription" : "subscriptions").")
        if overview.billCount > 0 { text = Text("\(text) Regular bills add \(overview.billTotals.sum(mainly: overview.currency, rounded: true)) a month.") }
        if overview.otherCurrencies.isEmpty == false {
            text = Text("\(text) Plus \(overview.otherCurrencies.listed) a month in other currencies.")
        }
        return text
    }
}

/// Asks before the system does, so its question comes as no surprise.
private struct ReminderNudge: View {
    let onAnswer: () -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                offer
                Spacer(minLength: 8)
                buttons
            }
            VStack(alignment: .leading, spacing: 14) {
                offer
                buttons
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Theme.Colors.accentSoft.opacity(0.6), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private var offer: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.Colors.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Want a reminder before each charge?").font(.system(size: 14.5, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                Text("Tally tells you two days ahead, while there’s still time to cancel.").font(.system(size: 13)).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            TallyActionButton(title: "Not now") { answer(false) }
            TallyActionButton(title: "Remind me", kind: .primary) { answer(true) }
        }
        .fixedSize()
    }

    private func answer(_ wantsReminders: Bool) {
        onAnswer()
        Task {
            let isAllowed = wantsReminders ? await Reminders.askPermission() : false
            store.change { $0.settings.reminderDays = isAllowed ? $0.settings.reminderDays : nil }
        }
    }
}

// MARK: - Coming up

private struct ComingUp: View {
    let due: [Library.Due]
    let currency: String
    @Environment(Navigator.self) private var navigator
    @Environment(LibraryStore.self) private var store

    private var total: String {
        Dictionary(due.map { ($0.plan.currency, $0.plan.amount ?? 0) }, uniquingKeysWith: +).sum(mainly: currency)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Over the next month") {
                Text(total).font(Theme.Typography.rounded(16, .bold)).foregroundStyle(Theme.Colors.textSecondary)
                    .help("Everything due, bills included")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                ForEach(due.prefix(6)) { item in
                    DueCard(due: item, today: store.today) { navigator.planID = item.plan.id }
                }
            }
            if due.count > 6 { LinkButton(title: "See all \(due.count) on the calendar") { navigator.go(to: .calendar) } }
        }
    }
}

private struct DueCard: View {
    let due: Library.Due
    let today: Day
    let action: () -> Void

    var body: some View {
        let isTrial = due.plan.status(on: due.day) == .trial
        let isSoon = due.day - today <= 3
        Button(action: action) {
            HStack(spacing: 12) {
                ServiceTile(due.plan, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(due.plan.name).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary).minimumScaleFactor(0.8)
                    Text("\(isTrial ? "Trial ends " : "")\(due.day.phrase(relativeTo: today))".capitalizedFirst).minimumScaleFactor(0.85)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isTrial ? Theme.Colors.warning : isSoon ? Theme.Colors.accent : Theme.Colors.textTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let amount = due.plan.amount {
                    Text(amount.money(due.plan.currency)).font(Theme.Typography.rounded(15, .bold)).foregroundStyle(Theme.Colors.textPrimary).fixedSize()
                }
            }
            .padding(14)
            .listCard()
        }
        .buttonStyle(PressableStyle())
        .hoverLift()
    }
}

// MARK: - Banners

private struct SampleBanner: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").foregroundStyle(Theme.Colors.accent)
            Text("You’re looking at made-up data.").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.Colors.textPrimary)
            Spacer()
            SolidAccentButton(title: "Use my own") { store.leaveSample() }
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 9)
        .background(Theme.Colors.accentSoft, in: .capsule)
    }
}

/// Progress for each source being read.
private struct UpdatingCard: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            ForEach(store.library.sources.filter { store.activity[$0.id] != nil }) { source in
                let activity = store.activity[source.id]
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(source.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                        Spacer()
                        Text(activity?.text ?? "").font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ProgressView(value: activity?.fraction).progressViewStyle(.linear).tint(Theme.Colors.accent)
                }
            }
        }
        .padding(18)
        .listCard()
    }
}

private struct NothingFoundYet: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.Colors.accent)
            Text("No subscriptions found yet").font(Theme.Typography.rounded(24)).foregroundStyle(Theme.Colors.textPrimary)
            Text("Your email and your bank each see things the other misses, so connect both for the full picture.")
                .font(.system(size: 14.5)).foregroundStyle(Theme.Colors.textSecondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            HStack(spacing: 10) {
                TallyActionButton(title: "Type one in") { navigator.sheet = .newPlan }
                TallyActionButton(title: "Add a source", kind: .primary) { navigator.go(to: .sources) }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
    }
}
