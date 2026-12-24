import SwiftUI
import TallyCore
import TallyLibrary

struct HistoryChart: View {
    let months: [Library.Month]
    let currency: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Int?

    private var selected: Library.Month? { months.first { $0.id == hovered } ?? months.last }

    var body: some View {
        let highest = max(1, months.map(\.total.doubleValue).max() ?? 1)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text((selected?.total ?? 0).money(currency)).font(Theme.Typography.rounded(26)).foregroundStyle(Theme.Colors.textPrimary)
                    .contentTransition(.numericText()).animation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion), value: hovered)
                Text(caption).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.Colors.textTertiary)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                    VStack(spacing: 8) {
                        GrowingBar(fraction: month.total.doubleValue / highest, isHighlighted: month.id == selected?.id, delay: Double(index) * 0.03)
                        Text(month.start.date().formatted(.dateTime.month(.narrow)))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(month.id == selected?.id ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                    .onHover { hovered = $0 ? month.id : hovered == month.id ? nil : hovered }
                    .onTapGesture { hovered = month.id }
                    .accessibilityElement()
                    .accessibilityLabel(month.start.date().formatted(.dateTime.month(.wide).year()))
                    .accessibilityValue(month.total.money(currency))
                }
            }
            .frame(height: 128)
        }
        .featureCard()
    }

    private var caption: String {
        guard let selected, selected.id != months.last?.id else { return "Spent on subscriptions so far this month" }
        return "Spent in \(selected.start.date().formatted(.dateTime.month(.wide).year()))"
    }
}

struct CategoryChart: View {
    let shares: [Library.Share]
    let currency: String

    var body: some View {
        let shown = shares.prefix(6)
        let highest = max(0.01, shown.first?.monthly.doubleValue ?? 1)
        VStack(alignment: .leading, spacing: 16) {
            Text("Where it goes").font(Theme.Typography.headline).foregroundStyle(Theme.Colors.textPrimary)
            VStack(spacing: 13) {
                ForEach(shown) { share in
                    VStack(spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(share.category).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.Colors.textPrimary)
                            Spacer()
                            Text(share.monthly.money(currency)).font(Theme.Typography.rounded(13.5, .bold)).foregroundStyle(Theme.Colors.textSecondary)
                        }
                        GeometryReader { space in
                            Capsule().fill(Theme.Colors.accentSoft)
                            Capsule().fill(Theme.Colors.accent).frame(width: max(6, space.size.width * share.monthly.doubleValue / highest))
                        }
                        .frame(height: 6)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .featureCard()
    }
}
