import SwiftUI
import TallyCore
import TallyLibrary

/// The next month in tally strokes: a short one for each quiet day, a tall
/// coral one for each day that charges, taller the more it takes.
struct MonthStrip: View {
    let due: [Library.Due]
    let today: Day
    let open: (UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    private static let dayWidth: CGFloat = 23
    private static let tallest: CGFloat = 64

    var body: some View {
        let byDay = Dictionary(grouping: due) { $0.day - today }
        let heights = Self.heights(byDay)
        let first = byDay.keys.min() ?? 0
        ViewThatFits(in: .horizontal) {
            strokes(byDay, heights: heights)
            // A phone shows half the month and scrolls to the rest. It opens on the
            // first charge when that one is further off than the narrowest phone shows,
            // and opens again when another list or a new day brings another first charge.
            ScrollView(.horizontal) { strokes(byDay, heights: heights).padding(.horizontal, Theme.Layout.margin) }
                .defaultScrollAnchor(UnitPoint(x: first > 12 ? Double(first) / 31 : 0, y: 0), for: .initialOffset)
                .id(first)
                #if os(iOS)
                .scrollIndicators(.hidden)
                #endif
                .padding(.horizontal, -Theme.Layout.margin)
        }
        .onAppear { withAnimation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion)) { isDrawn = true } }
    }

    /// Each day against the biggest day in the same currency, because Tally never
    /// guesses exchange rates. The square root keeps a small charge visible.
    private static func heights(_ byDay: [Int: [Library.Due]]) -> [Int: CGFloat] {
        let totals = byDay.mapValues { due in Dictionary(due.map { ($0.plan.currency, ($0.plan.amount ?? 0).doubleValue) }, uniquingKeysWith: +) }
        let largest = totals.values.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
        return totals.mapValues { day in
            let share = day.map { $0.value / max(largest[$0.key] ?? 0, 0.01) }.max() ?? 0
            return 20 + (tallest - 20) * share.squareRoot()
        }
    }

    private func strokes(_ byDay: [Int: [Library.Due]], heights: [Int: CGFloat]) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0...31, id: \.self) { offset in
                let day = today.adding(days: offset)
                let due = byDay[offset] ?? []
                VStack(spacing: 6) {
                    if due.isEmpty {
                        Capsule().fill(Theme.Colors.ink.opacity(0.16)).frame(width: 2.5, height: 12)
                    } else {
                        charge(due, height: heights[offset] ?? 0)
                    }
                    Text(label(for: day, offset: offset, isCharged: due.isEmpty == false))
                        .font(.caption2.weight(due.isEmpty ? .regular : .semibold).monospacedDigit())
                        .foregroundStyle(due.isEmpty ? Theme.Colors.inkFaint : Theme.Colors.ink)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .fixedSize()
                        .frame(width: Self.dayWidth, height: 14, alignment: offset == 0 ? .leading : .center)
                        .accessibilityHidden(true)
                }
                // The word "Today" is wider than a number, so its day is too.
                .frame(minWidth: offset == 0 ? 36 : Self.dayWidth, idealWidth: offset == 0 ? 36 : Self.dayWidth, maxWidth: .infinity, alignment: offset == 0 ? .bottomLeading : .bottom)
                .accessibilityHidden(due.isEmpty)
            }
        }
        // Set ahead of time, so nothing below moves while the strokes grow.
        .frame(height: 20 + (byDay.map { (heights[$0.key] ?? 0) + ($0.value.count > 1 ? 45 : 29) }.max() ?? 12), alignment: .bottom)
    }

    /// Opens the subscription, or asks which one when a day has several.
    private func charge(_ due: [Library.Due], height: CGFloat) -> some View {
        Group {
            if due.count == 1 {
                Button { open(due[0].plan.id) } label: { mark(due, height: height) }
            } else {
                Menu {
                    ForEach(due) { item in Button([item.plan.name, item.plan.amount?.money(item.plan.currency)].compactMap(\.self).joined(separator: ", ")) { open(item.plan.id) } }
                } label: {
                    mark(due, height: height)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
            }
        }
        .buttonStyle(.plain)
        .help(due.map(describe).joined(separator: "\n"))
        .accessibilityLabel(due.map(describe).joined(separator: ", "))
    }

    private func mark(_ due: [Library.Due], height: CGFloat) -> some View {
        VStack(spacing: 5) {
            VStack(spacing: -8) {
                ForEach(due.prefix(due.count > 2 ? 1 : 2)) { item in ServiceIcon(item.plan, size: 21).iconEdge() }
                if due.count > 2 {
                    Text("+\(due.count - 1)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.Colors.inkSoft)
                        .frame(width: 21, height: 21)
                        .background(Theme.Colors.plainIcon, in: .rect(cornerRadius: 5, style: .continuous))
                        .iconEdge()
                }
            }
            Capsule().fill(Theme.Colors.coral).frame(width: 4, height: isDrawn ? height : 12)
        }
        .contentShape(.rect)
    }

    private func describe(_ due: Library.Due) -> String {
        [due.plan.name, due.plan.amount?.money(due.plan.currency), due.day.label(relativeTo: today)].compactMap(\.self).joined(separator: ", ")
    }

    /// Only days worth finding: today, the ones that charge, and a new month.
    private func label(for day: Day, offset: Int, isCharged: Bool) -> String {
        let number = day.components.day
        if offset == 0 { return "Today" }
        if number == 1 { return day.date().formatted(.dateTime.month(.abbreviated)) }
        return isCharged ? "\(number)" : ""
    }
}

private extension View {
    /// A thin edge in the page's colour, so icons can overlap.
    func iconEdge() -> some View {
        padding(1.5).background(Theme.Colors.ground, in: .rect(cornerRadius: 6.5, style: .continuous))
    }
}

/// One charge on one line: when, who, how much. Stacked in large text.
struct ChargeRow: View {
    let day: Day
    let plan: Plan
    let amount: Decimal?
    let today: Day
    var isPaid = false
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    /// Where the hairline under a row starts.
    static let inset: CGFloat = dateWidth + 12
    #if os(macOS)
    private static let dateWidth: CGFloat = 66
    #else
    private static let dateWidth: CGFloat = 78
    #endif

    var body: some View {
        let isTrial = isPaid == false && plan.status(on: day) == .trial
        let isLarge = textSize.isAccessibilitySize
        Button(action: action) {
            HStack(spacing: 12) {
                if isLarge == false { date.frame(width: Self.dateWidth, alignment: .leading) }
                ServiceIcon(plan, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    if isLarge { date }
                    Text(plan.name).foregroundStyle(Theme.Colors.ink)
                    if isTrial { Text("Trial ends").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.warning) }
                    if isLarge { price }
                }
                .lineLimit(isLarge ? nil : 1)
                Spacer(minLength: 8)
                if isLarge == false { price }
            }
            .padding(.vertical, 9)
        }
        .buttonStyle(.row)
    }

    @ViewBuilder private var price: some View {
        if let amount { Text(amount.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(isPaid ? Theme.Colors.inkSoft : Theme.Colors.ink) }
    }

    private var date: some View {
        // The lists it sits in are never longer than a month, so no year.
        Text(day - today == 0 ? "Today" : day - today == 1 ? "Tomorrow" : day.date().formatted(.dateTime.month(.abbreviated).day()))
            .monospacedDigit()
            .foregroundStyle(day - today <= 1 && isPaid == false ? Theme.Colors.coralText : Theme.Colors.inkSoft)
            .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.8)
    }
}
