import SwiftUI
import TallyCore
import TallyLibrary

/// The next month in tally strokes: a short one for each quiet day, and for each
/// day that charges a tall one with the service on top, taller the more it takes.
struct MonthStrip: View {
    let due: [Library.Due]
    let today: Day
    let open: (Plan, String?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    /// How wide a day is, and the icon on it. With its rim the icon is no wider, so two days in a row stay apart.
    private struct Size { let day, icon: CGFloat }
    private static let full = Size(day: 29, icon: 23)
    /// To show the whole month at once, in a window or on an iPad.
    private static let whole = [Size(day: 26, icon: 21), Size(day: 21, icon: 16)]
    private static let todayWidth: CGFloat = 44
    private static let tallest: CGFloat = 118
    private static let shortest: CGFloat = 26

    var body: some View {
        let byDay = Dictionary(grouping: due) { $0.day - today }
        let heights = Self.heights(byDay)
        let first = byDay.keys.min() ?? 0
        ViewThatFits(in: .horizontal) {
            ForEach(Self.whole, id: \.day) { strokes(byDay, heights: heights, size: $0) }
            // A phone shows half the month and scrolls to the rest. It opens on the
            // first charge when that one is further off than the narrowest phone shows,
            // and opens again when another list or a new day brings another first charge.
            ScrollView(.horizontal) { strokes(byDay, heights: heights, size: Self.full).padding(.horizontal, Theme.Layout.margin) }
                .defaultScrollAnchor(UnitPoint(x: first > 10 ? Double(first) / 31 : 0, y: 0), for: .initialOffset)
                .id(first)
                #if os(iOS)
                .scrollIndicators(.hidden)
                #endif
                .padding(.horizontal, -Theme.Layout.margin)
        }
        .onAppear { isDrawn = true }
    }

    /// Each day against the biggest day in the same currency, because Tally never
    /// guesses exchange rates. The square root keeps a small charge visible.
    private static func heights(_ byDay: [Int: [Library.Due]]) -> [Int: CGFloat] {
        let totals = byDay.mapValues { due in Dictionary(due.map { ($0.plan.currency, ($0.plan.amount ?? 0).doubleValue) }, uniquingKeysWith: +) }
        let largest = totals.values.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
        return totals.mapValues { day in
            let share = day.map { $0.value / max(largest[$0.key] ?? 0, 0.01) }.max() ?? 0
            return shortest + (tallest - shortest) * share.squareRoot()
        }
    }

    private func strokes(_ byDay: [Int: [Library.Due]], heights: [Int: CGFloat], size: Size) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0...31, id: \.self) { offset in
                let day = today.adding(days: offset)
                let due = byDay[offset] ?? []
                let width = offset == 0 ? Self.todayWidth : size.day
                VStack(spacing: 8) {
                    if due.isEmpty {
                        Capsule().fill(Theme.Colors.cream.opacity(0.45)).frame(width: 5, height: 18)
                    } else {
                        charge(due, height: heights[offset] ?? 0, iconSize: size.icon, delay: Double(offset) * 0.012)
                    }
                    Text(label(for: day, offset: offset, isCharged: due.isEmpty == false))
                        .font(Theme.Typography.strokeLabel.weight(due.isEmpty ? .bold : .heavy).monospacedDigit())
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .fixedSize()
                        .frame(width: width, height: 16, alignment: offset == 0 ? .leading : .center)
                        .accessibilityHidden(true)
                }
                // The word "Today" is wider than a number, so its day is too.
                .frame(minWidth: width, idealWidth: width, maxWidth: .infinity, alignment: offset == 0 ? .bottomLeading : .bottom)
                .accessibilityHidden(due.isEmpty)
            }
        }
        // Set ahead of time, so nothing below moves while the strokes grow.
        .frame(height: 24 + (byDay.map { (heights[$0.key] ?? 0) + ChargeStroke.top(of: $0.value.count, iconSize: size.icon) }.max() ?? 18), alignment: .bottom)
    }

    /// Opens the subscription, or asks which one when a day has several.
    private func charge(_ due: [Library.Due], height: CGFloat, iconSize: CGFloat, delay: Double) -> some View {
        let id = due.count == 1 ? "strip-\(due[0].id)" : nil
        let stroke = ChargeStroke(services: due.map { ($0.plan.name, $0.plan.brandID) }, height: isDrawn ? height : 10, iconSize: iconSize, id: id)
            .animation(Theme.Animation.whenAllowed(Theme.Animation.smooth.delay(delay), reduceMotion: reduceMotion), value: isDrawn)
        return Group {
            if due.count == 1 {
                Button { open(due[0].plan, id) } label: { stroke }
            } else {
                Menu {
                    ForEach(due) { item in Button([item.plan.name, item.plan.amount?.money(item.plan.currency)].compactMap(\.self).joined(separator: ", ")) { open(item.plan, nil) } }
                } label: {
                    stroke
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
            }
        }
        .buttonStyle(.plain)
        .help(due.map(describe).joined(separator: "\n"))
        .accessibilityLabel(due.map(describe).joined(separator: ", "))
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
