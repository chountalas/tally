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
    @AppStorage("hidesSourceOffer") private var hidesSourceOffer = false

    /// Once there is something to remind about.
    private var canOfferReminders: Bool {
        store.isSample == false && store.library.settings.reminderDays != nil && store.overview.nextMonth.isEmpty == false
    }

    /// Everything was typed in, so nothing is found by itself yet.
    private var canOfferSource: Bool { store.isSample == false && store.library.sources.isEmpty }

    private var troubled: [Source] { store.library.sources.filter { source in source.problem != nil && firstReads.contains { $0.id == source.id } == false } }

    /// Reading a source for the first time takes minutes. Later checks take seconds, so those go unannounced.
    private var firstReads: [Source] { store.library.sources.filter { $0.lastChecked == nil && store.activity[$0.id] != nil } }

    private var isEmpty: Bool {
        store.library.plans.contains(where: \.isListed) == false && store.overview.questions.isEmpty && store.overview.notices.isEmpty
    }

    var body: some View {
        Group {
            #if os(iOS)
            if search.isEmpty { page.refreshable { await store.update()?.value } } else { Page { PlanSections(search: search) } }
            #else
            page
            #endif
        }
        #if os(iOS)
        .searchable(text: $search, prompt: "Search")
        .searchToolbarBehavior(.minimize)
        #endif
        .task(id: canOfferReminders) { isPermissionUndecided = await Reminders.isUndecided() }
    }

    private var page: some View {
        FieldPage(field: .coral, title: navigator.screen.title) { top } content: { rest }
    }

    /// What it costs and what is next.
    @ViewBuilder private var top: some View {
        let overview = store.overview
        if store.isSample { SampleNote().padding(.bottom, 18) }
        if firstReads.isEmpty == false { FirstReads(sources: firstReads).padding(.bottom, 28) }
        if isEmpty {
            if firstReads.isEmpty {
                Text("No subscriptions found yet").font(Theme.Typography.welcome).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("Your email and your bank each see things the other misses.").font(Theme.Typography.lead).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
        } else {
            Total(overview: overview)
            if overview.nextMonth.isEmpty == false {
                MonthStrip(due: overview.nextMonth, today: store.today) { navigator.open($0, from: $1) }.padding(.top, 26)
            }
        }
    }

    private var attention: NeedsAttention {
        NeedsAttention(
            troubled: troubled, questions: store.overview.questions, notices: store.overview.notices,
            offersSource: canOfferSource && hidesSourceOffer == false, offersReminders: canOfferReminders && isPermissionUndecided, hideSourceOffer: { hidesSourceOffer = true },
            onAnswerReminders: { isPermissionUndecided = false }
        )
    }

    #if os(macOS)
    private var wall: PriceWall {
        PriceWall(plans: store.library.plans.filter { $0.isRunning(on: store.today) && $0.isBill == false }, currency: store.overview.currency)
    }
    #endif

    @ViewBuilder private var rest: some View {
        if isEmpty {
            Troubles(sources: troubled)
            if firstReads.isEmpty { MoreWays() }
        } else {
            #if os(iOS)
            attention
            PlanSections(search: "")
            #else
            let asks = attention
            if asks.isEmpty || wall.isEmpty {
                asks
                wall
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 36) {
                        asks.frame(minWidth: 320, idealWidth: 320, maxWidth: .infinity, alignment: .leading)
                        wall.frame(minWidth: 320, idealWidth: 320, maxWidth: .infinity)
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                        asks
                        wall
                    }
                }
            }
            #endif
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
        VStack(alignment: .leading, spacing: 8) {
            Headline(total.money(overview.currency))
                .contentTransition(.numericText(value: total.doubleValue))
                .animation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion), value: total)
                .accessibilityAddTraits(.isHeader)
            // Each sentence on its own line where they don't fit on one.
            ViewThatFits(in: .horizontal) {
                Text(details.joined(separator: " ")).lineLimit(1)
                Text(details.joined(separator: "\n")).fixedSize(horizontal: false, vertical: true)
            }
            .font(Theme.Typography.lead)
        }
        .accessibilityElement(children: .combine)
    }

    private var details: [String] {
        let year = (total * 12).money(overview.currency, rounded: true)
        if isBills {
            let others = overview.billTotals.filter { [overview] in $0.key != overview.currency && $0.value > 0 }
            return ["a month in bills, or \(year) a year.", "No paid subscriptions right now."] + (others.isEmpty ? [] : ["Plus \(others.listed) a month in other currencies."])
        }
        let unpriced = overview.unpricedCount
        var details = overview.subscriptionCount == 0 ? ["a month. No paid subscriptions right now."]
            : unpriced == overview.subscriptionCount ? ["a month so far."] : ["a month, or \(year) a year."]
        if unpriced > 0 { details.append("\(unpriced) \(unpriced == 1 ? "has" : "have") no price yet.") }
        if overview.billTotals.values.contains(where: { $0 > 0 }) {
            details.append("Bills are another \(overview.billTotals.sum(mainly: overview.currency, rounded: true)) a month.")
        } else if overview.billCount > 0 {
            details.append("\(overview.billCount) \(overview.billCount == 1 ? "bill has" : "bills have") no price yet.")
        }
        if overview.otherCurrencies.isEmpty == false { details.append("Plus \(overview.otherCurrencies.listed) a month in other currencies.") }
        return details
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
        .font(.system(.callout, design: .rounded, weight: .semibold))
    }

    @ViewBuilder private var note: some View {
        Text("This is made-up data.")
        Button { store.leaveSample() } label: { Text("Use my own").underline().contentShape(.rect) }.buttonStyle(.plain)
    }
}

private struct FirstReads: View {
    let sources: [Source]
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            ForEach(sources) { source in
                let activity = store.activity[source.id]
                ProgressView(value: activity?.fraction) {
                    HStack {
                        Text(source.name)
                        Spacer()
                        Text(activity?.text ?? "").monospacedDigit()
                    }
                    .font(Theme.Typography.lead)
                }
                .progressViewStyle(.linear)
                .tint(Theme.Colors.cream)
            }
        }
    }
}

/// Other places to look when the first came up empty.
private struct MoreWays: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let sources = store.library.sources
        VStack(spacing: 0) {
            #if os(macOS)
            if sources.contains(where: { $0.kind == .appleMail }) == false { WayRow.appleMail { AppleMailFolder.ask() } }
            #endif
            if sources.contains(where: { $0.kind.isMail }) == false { WayRow.mail { navigator.sheet = .mail } }
            if sources.contains(where: { $0.kind == .bank }) == false { WayRow.bank { navigator.sheet = .bank } }
            WayRow.file { navigator.isPickingFile = true }
            WayRow.picking { navigator.sheet = .picker }
        }
    }
}

private extension Source.Kind {
    var isMail: Bool {
        switch self {
        case .mail, .google: true
        case .appleMail, .bank, .file: false
        }
    }
}
