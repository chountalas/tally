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

    #if os(macOS)
    private static let step: CGFloat = 34
    #else
    private static let step: CGFloat = 44
    #endif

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
        FieldPage(field: .coral, title: start.date().formatted(.dateTime.month(.wide).year())) {
            heading(entries)
            // One month is no comparison.
            if history.count(where: { $0.total > 0 }) > 1 {
                YearStrip(months: history, currency: store.overview.currency, offset: $navigator.month).padding(.top, 20)
            }
        } content: {
            MonthGrid(start: start, days: end.components.day, entries: entries, today: store.today) { navigator.open($0, from: $1) }
                // Seven columns have no room for larger. The lists below grow all the way.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            agenda(entries)
        }
    }

    private func heading(_ entries: [CalendarEntry]) -> some View {
        let isLarge = textSize.isAccessibilitySize
        let line = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        // This year goes without saying.
        let isThisYear = start.components.year == store.today.components.year
        return VStack(alignment: .leading, spacing: 8) {
            line {
                Headline(start.date().formatted(isThisYear ? .dateTime.month(.wide) : .dateTime.month(.abbreviated).year()), size: Theme.Typography.headline * 0.68).accessibilityAddTraits(.isHeader)
                if isLarge == false { Spacer(minLength: 8) }
                HStack(spacing: 8) {
                    step("Previous month", icon: "chevron.left", by: -1).disabled(offset <= -11)
                    step("Next month", icon: "chevron.right", by: 1).disabled(offset >= 24)
                    if isLarge { todayLink.padding(.leading, 12) }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(summary(of: entries))
                if isLarge == false {
                    Spacer(minLength: 0)
                    todayLink
                }
            }
            .font(Theme.Typography.lead)
        }
    }

    @ViewBuilder private var todayLink: some View {
        if offset != 0 {
            // Easy to hit without taking more room.
            Button { navigator.month = 0 } label: { Text("Today").underline().fixedSize().padding(.vertical, 10).padding(.horizontal, 12).contentShape(.rect) }
                .buttonStyle(.plain).font(Theme.Typography.lead).padding(.vertical, -10).padding(.horizontal, -12)
        }
    }

    private func step(_ label: String, icon: String, by months: Int) -> some View {
        Button { navigator.month += months } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .heavy)).frame(width: Self.step, height: Self.step).background(Field.coral.soft, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain)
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
        return "\(paid), \(entries.contains { $0.isPaid == false } ? total(paid: false) : "nothing") to come"
    }

    @ViewBuilder
    private func agenda(_ entries: [CalendarEntry]) -> some View {
        let groups = [("To come", entries.filter { $0.isPaid == false }), ("Paid", entries.filter(\.isPaid).reversed())]
        ForEach(groups, id: \.0) { title, entries in
            if entries.isEmpty == false {
                PageSection(title: title) {
                    VStack(spacing: 0) {
                        ForEach(entries) { entry in
                            ChargeRow(day: entry.day, plan: entry.plan, amount: entry.amount, today: store.today, isPaid: entry.isPaid, id: "row-\(entry.id)") { navigator.open(entry.plan, from: "row-\(entry.id)") }
                        }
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
    let open: (Plan, String) -> Void

    private static let gap: CGFloat = 5
    @ScaledMetric(relativeTo: .callout) private var scale = 1.0

    var body: some View {
        let byDay = Dictionary(grouping: entries) { $0.day.components.day }
        let calendar = Calendar.current
        let blanks = (calendar.component(.weekday, from: start.date()) - calendar.firstWeekday + 7) % 7
        let weeks = (blanks + days + 6) / 7
        let symbols = calendar.shortStandaloneWeekdaySymbols
        VStack(spacing: Self.gap) {
            HStack(spacing: Self.gap) {
                ForEach(0..<7, id: \.self) { index in
                    Text(symbols[(index + calendar.firstWeekday - 1) % 7]).font(.system(size: 12 * min(scale, 1.4), weight: .bold, design: .rounded)).foregroundStyle(Theme.Colors.inkSoft).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 4)
            .accessibilityHidden(true)
            ForEach(0..<weeks, id: \.self) { week in
                HStack(spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { weekday in
                        // The days before the 1st and after the last line the month up.
                        let day = week * 7 + weekday - blanks + 1
                        if (1...days).contains(day) {
                            DayCell(day: start.adding(days: day - 1), entries: byDay[day] ?? [], today: today, scale: scale, open: open)
                        } else {
                            Color.clear
                        }
                    }
                }
                .frame(height: DayCell.height(scale))
            }
        }
        .padding(.horizontal, -Self.edge)
    }

    /// Seven days need a little more room than a phone's margins leave.
    #if os(macOS)
    private static let edge: CGFloat = 0
    #else
    private static let edge: CGFloat = 8
    #endif
}

/// A day, filled with the colour of whoever charges on it. What is paid already is faded.
private struct DayCell: View {
    let day: Day
    let entries: [CalendarEntry]
    let today: Day
    /// Of the text. The logo stays as it is.
    let scale: CGFloat
    let open: (Plan, String) -> Void

    /// Room for the number over the logo.
    static func height(_ scale: CGFloat) -> CGFloat { below + 16 * scale }

    #if os(macOS)
    private static let below: CGFloat = 58
    private static let markSize: CGFloat = 26
    #else
    private static let below: CGFloat = 40
    private static let markSize: CGFloat = 20
    #endif
    private static let corner: CGFloat = 15
    private static let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)

    var body: some View {
        if entries.isEmpty {
            number(day == today ? Theme.Colors.coralText : day < today ? Theme.Colors.inkFaint : Theme.Colors.ink)
                .background(Theme.Colors.ink.opacity(0.05), in: Self.shape)
                .overlay { ring }
        } else {
            Opener(entries: entries) { open($0, "day-\(day.number)") } label: { filled }
        }
    }

    private var filled: some View {
        // Two fit side by side. Of more, the first shows and the rest are counted.
        let shown = Array(entries.prefix(entries.count > 2 ? 1 : 2))
        return HStack(spacing: 0) {
            ForEach(shown) { item in
                let look = DayLook(field: .of(item.plan), isPaid: item.isPaid)
                ServiceMark(item.plan, size: entries.count > 1 ? Self.markSize * 0.8 : Self.markSize)
                    .foregroundStyle(look.mark)
                    .padding(.top, 16 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(look.fill)
                    // Over one colour, not across two.
                    .overlay { if item.id == entries[0].id { number(look.ink) } }
            }
            if entries.count > shown.count {
                Text("+\(entries.count - shown.count)")
                    .font(.system(size: 13 * min(scale, 1.4), weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.Colors.ink)
                    .padding(.top, 16 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.Colors.ink.opacity(0.1))
            }
        }
        .clipShape(Self.shape)
        .overlay { ring }
        .growsIntoPage("day-\(day.number)", corner: Self.corner)
        .contentShape(Self.shape)
    }

    /// Around today. Only a charge fills a day, and a line of the page keeps the ring apart from a red or orange one.
    @ViewBuilder private var ring: some View {
        if day == today {
            if entries.isEmpty == false { Self.shape.strokeBorder(Theme.Colors.ground, lineWidth: 5) }
            Self.shape.strokeBorder(Theme.Colors.coral, lineWidth: 3)
        }
    }

    private func number(_ color: Color) -> some View {
        Text("\(day.components.day)")
            .font(.system(size: 13 * scale, weight: day < today ? .semibold : .heavy, design: .rounded).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(color)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The colours of a charge on the calendar.
private struct DayLook {
    let field: Field
    let isPaid: Bool

    var fill: Color { isPaid ? field.onPage.opacity(0.12) : field.fill }
    var mark: Color { isPaid ? field.deep : field.mark }
    var ink: Color { isPaid ? Theme.Colors.inkSoft : field.ink }
}

/// Opens the subscription, or asks which one when there are several.
private struct Opener<Content: View>: View {
    let entries: [CalendarEntry]
    let open: (Plan) -> Void
    @ViewBuilder let label: Content

    var body: some View {
        Group {
            if entries.count == 1 {
                Button { open(entries[0].plan) } label: { label }
            } else {
                Menu {
                    ForEach(entries) { item in Button(describe(item)) { open(item.plan) } }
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
