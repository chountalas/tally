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
        let largest = byDay.values.map(Self.total).max() ?? 1
        ViewThatFits(in: .horizontal) {
            strokes(byDay, largest: largest)
            // A phone shows half the month and scrolls to the rest.
            ScrollView(.horizontal) { strokes(byDay, largest: largest).padding(.horizontal, Theme.Layout.margin) }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -Theme.Layout.margin)
        }
        .onAppear { withAnimation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion)) { isDrawn = true } }
    }

    private static func total(_ due: [Library.Due]) -> Double {
        due.reduce(0) { $0 + ($1.plan.amount ?? 0).doubleValue }
    }

    /// The square root keeps a small charge next to a big one visible.
    private static func height(of due: [Library.Due], largest: Double) -> CGFloat {
        20 + (tallest - 20) * (total(due) / max(largest, 0.01)).squareRoot()
    }

    private func strokes(_ byDay: [Int: [Library.Due]], largest: Double) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0...31, id: \.self) { offset in
                let day = today.adding(days: offset)
                let due = byDay[offset] ?? []
                VStack(spacing: 6) {
                    if due.isEmpty {
                        Capsule().fill(Theme.Colors.ink.opacity(0.16)).frame(width: 2.5, height: 12)
                    } else {
                        charge(due, height: Self.height(of: due, largest: largest))
                    }
                    Text(label(for: day, offset: offset, isCharged: due.isEmpty == false))
                        .font(.caption2.weight(due.isEmpty ? .regular : .semibold).monospacedDigit())
                        .foregroundStyle(due.isEmpty ? Theme.Colors.inkFaint : Theme.Colors.ink)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .fixedSize()
                        .frame(width: Self.dayWidth, height: 14, alignment: offset == 0 ? .leading : .center)
                        .accessibilityHidden(true)
                }
                .frame(minWidth: Self.dayWidth, idealWidth: Self.dayWidth, maxWidth: .infinity, alignment: .bottom)
                .accessibilityHidden(due.isEmpty)
            }
        }
        // Set ahead of time, so nothing below moves while the strokes grow.
        .frame(height: 20 + (byDay.values.map { Self.height(of: $0, largest: largest) + ($0.count > 1 ? 45 : 29) }.max() ?? 12), alignment: .bottom)
    }

    private func charge(_ due: [Library.Due], height: CGFloat) -> some View {
        Button { open(due[0].plan.id) } label: {
            VStack(spacing: 5) {
                VStack(spacing: -8) {
                    ForEach(due.prefix(2)) { item in
                        ServiceIcon(item.plan, size: 21).padding(1.5).background(Theme.Colors.ground, in: .rect(cornerRadius: 6.5, style: .continuous))
                    }
                }
                Capsule().fill(Theme.Colors.coral).frame(width: 4, height: isDrawn ? height : 12)
            }
            .contentShape(.rect)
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

/// One charge on one line: when, who, how much.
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
        Button(action: action) {
            HStack(spacing: 12) {
                if textSize.isAccessibilitySize == false { date.frame(width: Self.dateWidth, alignment: .leading) }
                ServiceIcon(plan, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    if textSize.isAccessibilitySize { date }
                    Text(plan.name).foregroundStyle(Theme.Colors.ink)
                    if isTrial { Text("Trial ends").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.warning) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if let amount { Text(amount.money(plan.currency)).font(Theme.Typography.money()).foregroundStyle(isPaid ? Theme.Colors.inkSoft : Theme.Colors.ink) }
            }
            .padding(.vertical, 9)
        }
        .buttonStyle(.row)
    }

    private var date: some View {
        Text(day - today == 0 ? "Today" : day - today == 1 ? "Tomorrow" : day.label(relativeTo: today))
            .monospacedDigit()
            .foregroundStyle(day - today <= 1 && isPaid == false ? Theme.Colors.coralText : Theme.Colors.inkSoft)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}
