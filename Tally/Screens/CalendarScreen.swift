import SwiftUI
import TallyCore
import TallyLibrary

/// Each month's charges: what was paid, and what is still to come.
struct CalendarScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset = 0

    private var start: Day {
        let parts = store.today.components
        return Day(parts.year, parts.month, 1).adding(months: offset)
    }

    var body: some View {
        let end = start.adding(months: 1).adding(days: -1)
        let entries = store.library.payments(from: start, through: min(end, store.today)).map(CalendarEntry.init)
            + store.library.due(from: start, through: end, today: store.today).map(CalendarEntry.init)
        OldPage(title: start.date().formatted(.dateTime.month(.wide).year()), detail: Text(summary(of: entries))) {
            HStack(spacing: 8) {
                if offset != 0 { TallyActionButton(title: "Today") { move(to: 0) } }
                RoundButton(icon: "chevron.left", label: "Previous month") { move(to: offset - 1) }.disabled(offset <= -12).opacity(offset <= -12 ? 0.4 : 1)
                RoundButton(icon: "chevron.right", label: "Next month") { move(to: offset + 1) }.disabled(offset >= 24).opacity(offset >= 24 ? 0.4 : 1)
            }
        } content: {
            grid(entries, days: end.components.day)
            agenda(entries)
        }
    }

    private func move(to month: Int) {
        withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion)) { offset = month }
    }

    private func summary(of entries: [CalendarEntry]) -> String {
        func total(paid: Bool) -> String {
            Dictionary(entries.filter { $0.isPaid == paid }.map { ($0.plan.currency, $0.amount ?? 0) }, uniquingKeysWith: +).sum(mainly: store.overview.currency)
        }
        if offset > 0 { return entries.isEmpty ? "Nothing due" : "\(total(paid: false)) due" }
        if offset < 0 { return entries.isEmpty ? "Nothing charged" : "\(total(paid: true)) paid" }
        guard entries.isEmpty == false else { return "Nothing this month" }
        let paid = entries.contains(where: \.isPaid) ? "\(total(paid: true)) paid" : "Nothing paid yet"
        return "\(paid), \(entries.contains { $0.isPaid == false } ? total(paid: false) : "nothing") still to come"
    }

    // MARK: Month

    private func grid(_ entries: [CalendarEntry], days: Int) -> some View {
        let byDay = Dictionary(grouping: entries) { $0.day.components.day }
        let calendar = Calendar.current
        let blanks = (calendar.component(.weekday, from: start.date()) - calendar.firstWeekday + 7) % 7
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { index in
                    Text(symbols[(index + calendar.firstWeekday - 1) % 7]).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                // The days before the 1st are the empty cells that line it up.
                ForEach((1 - blanks)...days, id: \.self) { day in
                    if day < 1 {
                        Color.clear
                    } else {
                        DayCell(day: day, entries: byDay[day] ?? [], isToday: start.adding(days: day - 1) == store.today, isPast: start.adding(days: day - 1) < store.today) { navigator.planID = $0 }
                    }
                }
            }
        }
        .padding(16)
        .listCard()
    }

    // MARK: List

    @ViewBuilder
    private func agenda(_ entries: [CalendarEntry]) -> some View {
        let groups = [("Still to come", entries.filter { $0.isPaid == false }), ("Paid", entries.filter(\.isPaid).reversed())]
        ForEach(groups, id: \.0) { title, entries in
            if entries.isEmpty == false {
                VStack(alignment: .leading, spacing: 10) {
                    GroupLabel(title)
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            AgendaRow(entry: entry, isTrial: entry.isPaid == false && entry.plan.status(on: entry.day) == .trial) { navigator.planID = entry.plan.id }
                            if entry.id != entries.last?.id { RowDivider(inset: 70) }
                        }
                    }
                    .listCard()
                }
            }
        }
    }
}

private struct CalendarEntry: Identifiable {
    let id: String
    let plan: Plan
    let day: Day
    let amount: Decimal?
    let isPaid: Bool

    init(_ due: Library.Due) {
        (id, plan, day, amount, isPaid) = (due.id, due.plan, due.day, due.plan.amount, false)
    }

    init(_ payment: Library.Payment) {
        (id, plan, day, amount, isPaid) = (payment.id, payment.plan, payment.day, payment.amount, true)
    }
}

private struct AgendaRow: View {
    let entry: CalendarEntry
    let isTrial: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(spacing: 1) {
                    Text(entry.day.date().formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary)
                    Text("\(entry.day.components.day)").font(Theme.Typography.rounded(19)).foregroundStyle(entry.isPaid ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                }
                .frame(width: 38)
                ServiceTile(entry.plan, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.plan.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                    Text(isTrial ? "Trial ends" : entry.plan.cadence.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(isTrial ? Theme.Colors.warning : Theme.Colors.textSecondary)
                }
                Spacer()
                if let amount = entry.amount {
                    Text(amount.money(entry.plan.currency)).font(Theme.Typography.rounded(15, .bold)).foregroundStyle(entry.isPaid ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

private struct DayCell: View {
    let day: Int
    let entries: [CalendarEntry]
    let isToday: Bool
    let isPast: Bool
    let open: (UUID) -> Void
    @Environment(\.horizontalSizeClass) private var width

    private var isCompact: Bool { width == .compact }

    var body: some View {
        VStack(alignment: isCompact ? .center : .leading, spacing: 5) {
            Text("\(day)")
                .font(.system(size: 12.5, weight: .bold)).monospacedDigit()
                .foregroundStyle(isToday ? Theme.Colors.onAccent : isPast ? Theme.Colors.textTertiary : Theme.Colors.textSecondary)
                .frame(minWidth: 22, minHeight: 22)
                .background(isToday ? Theme.Colors.accent : .clear, in: .circle)
            if isCompact {
                if entries.isEmpty == false {
                    Circle().fill(Theme.Colors.accent).frame(width: 6, height: 6)
                        .accessibilityElement().accessibilityLabel(entries.map(\.plan.name).formatted(.list(type: .and)))
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    tiles(3)
                    tiles(2)
                    tiles(1)
                }
                .opacity(isPast ? 0.55 : 1)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: isCompact ? 48 : 76, alignment: isCompact ? .top : .topLeading)
        .background(entries.isEmpty || isPast ? Theme.Colors.bgInset.opacity(isPast ? 0.5 : 1) : Theme.Colors.accentSoft.opacity(0.55), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func tiles(_ most: Int) -> some View {
        HStack(spacing: -7) {
            ForEach(entries.prefix(most)) { item in
                Button { open(item.plan.id) } label: {
                    ServiceTile(item.plan, size: 28).overlay { RoundedRectangle(cornerRadius: 28 * 0.28, style: .continuous).strokeBorder(Theme.Colors.bgCard, lineWidth: 1.5) }
                }
                .buttonStyle(.plain)
                .help("\(item.plan.name)\(item.amount.map { ", \($0.money(item.plan.currency))" } ?? "")")
                .accessibilityLabel(item.plan.name)
            }
            if entries.count > most { Text("+\(entries.count - most)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary).padding(.leading, 11).fixedSize() }
        }
    }
}
