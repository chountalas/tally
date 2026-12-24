import SwiftUI
import TallyLibrary

/// What was paid in each of the last twelve months, one stroke a month.
/// Pressing one shows that month.
struct YearStrip: View {
    let months: [Library.Month]
    let currency: String
    @Binding var offset: Int

    private static let tallest: CGFloat = 52

    var body: some View {
        let highest = max(1, months.map(\.total.doubleValue).max() ?? 1)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                let itsOffset = index - (months.count - 1)
                let isSelected = itsOffset == offset
                Button { offset = itsOffset } label: {
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(isSelected ? Theme.Colors.coral : Theme.Colors.coral.opacity(0.35))
                            .frame(width: 6, height: max(4, Self.tallest * month.total.doubleValue / highest))
                        Text(month.start.date().formatted(.dateTime.month(.narrow)))
                            .font(.caption2.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Theme.Colors.ink : Theme.Colors.inkFaint)
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("\(month.start.date().formatted(.dateTime.month(.wide).year())), \(month.total.money(currency))")
                .accessibilityLabel(month.start.date().formatted(.dateTime.month(.wide).year()))
                .accessibilityValue(month.total.money(currency))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(height: Self.tallest + 22)
    }
}
