import SwiftUI
import TallyCore
import TallyLibrary

/// Each month's charges, what was paid and what is still to come, with the past
/// year above to pick a month from.
struct CalendarScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize

    private var offset: Int { navigator.month }

    private var start: Day {
        let parts = store.today.components
        return Day(parts.year, parts.month, 1).adding(months: offset)
    }

    var body: some View {
        @Bindable var navigator = navigator
        let history = store.overview.history
        let end = start.adding(months: 1).adding(days: -1)
        let entries = store.library.payments(from: start, through: min(end, store.today)).map(CalendarEntry.init)
            + store.library.due(from: start, through: end, today: store.today).map(CalendarEntry.init)
        Page {
            VStack(alignment: .leading, spacing: 20) {
                heading(entries)
                // One month is no comparison.
                if history.count(where: { $0.total > 0 }) > 1 { YearStrip(months: history, currency: store.overview.currency, offset: $navigator.month) }
                MonthGrid(start: start, days: end.components.day, entries: entries, today: store.today) { navigator.planID = $0 }
            }
            agenda(entries)
        }
    }

    private func heading(_ entries: [CalendarEntry]) -> some View {
        let isLarge = textSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
        return line {
            VStack(alignment: .leading, spacing: 2) {
                Text(start.date().formatted(.dateTime.month(.wide).year())).font(Theme.Typography.pageTitle).foregroundStyle(Theme.Colors.ink).accessibilityAddTraits(.isHeader)
                Text(summary(of: entries)).foregroundStyle(Theme.Colors.inkSoft)
            }
            if isLarge == false {
                Spacer(minLength: 8)
                if offset != 0 { Button("Today") { navigator.month = 0 }.foregroundStyle(Theme.Colors.coralText) }
            }
            HStack(alignment: .firstTextBaseline, spacing: isLarge ? 16 : 4) {
                step("Previous month", icon: "chevron.left", by: -1).disabled(offset <= -11)
                step("Next month", icon: "chevron.right", by: 1).disabled(offset >= 24)
                if offset != 0, isLarge { Button("Today") { navigator.month = 0 }.foregroundStyle(Theme.Colors.coralText) }
            }
            // The arrows line up with the page edge, not their tap area.
            .padding(isLarge ? .leading : .trailing, -12)
        }
        .buttonStyle(.borderless)
    }

    private func step(_ label: String, icon: String, by months: Int) -> some View {
        Button { navigator.month += months } label: {
            Image(systemName: icon).fontWeight(.semibold).frame(minWidth: 36, minHeight: 36).contentShape(.rect)
        }
        .accessibilityLabel(label)
        .help(label)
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

    @ViewBuilder
    private func agenda(_ entries: [CalendarEntry]) -> some View {
        let groups = [("Still to come", entries.filter { $0.isPaid == false }), ("Paid", entries.filter(\.isPaid).reversed())]
        ForEach(groups, id: \.0) { title, entries in
            if entries.isEmpty == false {
                PageSection(title: title) {
                    Rows(items: entries, inset: ChargeRow.inset) { entry in
                        ChargeRow(day: entry.day, plan: entry.plan, amount: entry.amount, today: store.today, isPaid: entry.isPaid) { navigator.planID = entry.plan.id }
                    }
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

private struct MonthGrid: View {
    let start: Day
    let days: Int
    let entries: [CalendarEntry]
    let today: Day
    let open: (UUID) -> Void

    var body: some View {
        let byDay = Dictionary(grouping: entries) { $0.day.components.day }
        let calendar = Calendar.current
        let blanks = (calendar.component(.weekday, from: start.date()) - calendar.firstWeekday + 7) % 7
        let weeks = (blanks + days + 6) / 7
        let symbols = calendar.shortStandaloneWeekdaySymbols
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(symbols[(index + calendar.firstWeekday - 1) % 7]).font(.caption).foregroundStyle(Theme.Colors.inkFaint).lineLimit(1).frame(maxWidth: .infinity)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
            ForEach(0..<weeks, id: \.self) { week in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<7, id: \.self) { weekday in
                        // The days before the 1st and after the last line the month up.
                        let day = week * 7 + weekday - blanks + 1
                        if (1...days).contains(day) {
                            DayCell(day: start.adding(days: day - 1), entries: byDay[day] ?? [], today: today, open: open)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
                .padding(.vertical, 5)
                .overlay(alignment: .top) { Theme.Colors.hairline.frame(height: 1) }
            }
            // Seven columns only get so wide.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }
}

private struct DayCell: View {
    let day: Day
    let entries: [CalendarEntry]
    let today: Day
    let open: (UUID) -> Void
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        Group {
            if width == .compact {
                // The strokes are too thin to press, so the whole day is.
                if entries.isEmpty { compact } else { Opener(entries: entries, open: open) { compact } }
            } else {
                VStack(spacing: 4) {
                    number
                    icons
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var number: some View {
        let isToday = day == today
        return Text("\(day.components.day)")
            .font(.callout.weight(isToday ? .semibold : .regular)).monospacedDigit()
            .foregroundStyle(isToday ? Theme.Colors.onCoral : day < today ? Theme.Colors.inkFaint : Theme.Colors.ink)
            .frame(minWidth: 26, minHeight: 26)
            .background { if isToday { Circle().fill(Theme.Colors.coral).aspectRatio(contentMode: .fill) } }
    }

    /// A stroke for each charge, or the number once a group of five is full.
    private var compact: some View {
        let paid = entries.allSatisfy(\.isPaid)
        return VStack(spacing: 4) {
            number
            Group {
                if entries.count > 5 {
                    Text("\(entries.count)").font(.system(.footnote, design: .rounded, weight: .bold)).foregroundStyle(paid ? Theme.Colors.inkFaint : Theme.Colors.coralText).fixedSize()
                } else {
                    TallyGroup(count: entries.count)
                        .stroke(paid ? Theme.Colors.inkFaint : Theme.Colors.coral, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .offset(x: entries.isEmpty ? 0 : 7 - CGFloat(min(entries.count, 4)) * 2)
                        .frame(width: 18, height: 14)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    private var icons: some View {
        let shown = entries.count > 3 ? 2 : 3
        return HStack(spacing: -5) {
            ForEach(entries.prefix(shown)) { item in
                Opener(entries: [item], open: open) {
                    ServiceIcon(item.plan, size: 26).padding(1.5).background(Theme.Colors.ground, in: .rect(cornerRadius: 8, style: .continuous))
                }
                .opacity(item.isPaid ? 0.5 : 1)
            }
            if entries.count > shown {
                Opener(entries: Array(entries.dropFirst(shown)), open: open) {
                    Text("+\(entries.count - shown)").font(.caption).foregroundStyle(Theme.Colors.inkSoft).fixedSize().padding(.leading, 9).padding(.trailing, 4).frame(maxHeight: .infinity).contentShape(.rect)
                }
            }
        }
        .frame(height: 30)
    }
}

/// Opens the subscription, or asks which one when there are several.
private struct Opener<Content: View>: View {
    let entries: [CalendarEntry]
    let open: (UUID) -> Void
    @ViewBuilder let label: Content

    var body: some View {
        Group {
            if entries.count == 1 {
                Button { open(entries[0].plan.id) } label: { label }
            } else {
                Menu {
                    ForEach(entries) { item in Button(describe(item)) { open(item.plan.id) } }
                } label: {
                    label
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
            }
        }
        .buttonStyle(.plain)
        .help(entries.map(describe).joined(separator: "\n"))
        .accessibilityLabel("\(entries[0].day.date().formatted(.dateTime.month(.wide).day())): \(entries.map(describe).joined(separator: ", "))")
    }

    private func describe(_ item: CalendarEntry) -> String {
        [item.plan.name, item.amount?.money(item.plan.currency)].compactMap(\.self).joined(separator: ", ")
    }
}
