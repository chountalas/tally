import SwiftUI
import TallyLibrary

/// What was paid in each of the last twelve months, one stroke a month.
/// Pressing one shows that month.
struct YearStrip: View {
    let months: [Library.Month]
    let currency: String
    @Binding var offset: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let tallest: CGFloat = 92

    var body: some View {
        let highest = max(1, months.map(\.total.doubleValue).max() ?? 1)
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                let itsOffset = index - (months.count - 1)
                let isSelected = itsOffset == offset
                let name = month.start.date().formatted(.dateTime.month(.wide).year())
                let paid = month.byCurrency.sum(mainly: currency)
                Button { offset = itsOffset } label: {
                    VStack(spacing: 8) {
                        Capsule()
                            .fill(Theme.Colors.cream)
                            .opacity(isSelected ? 1 : 0.42)
                            // A month without charges is only a dash.
                            .frame(width: 16, height: month.byCurrency.isEmpty ? 5 : max(16, Self.tallest * month.total.doubleValue / highest))
                        Text(month.start.date().formatted(.dateTime.month(.narrow)))
                            .font(Theme.Typography.strokeLabel)
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("\(name), \(paid)")
                .accessibilityLabel(name)
                .accessibilityValue(paid)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(height: Self.tallest + 26)
        .padding(.horizontal, -6)
        .animation(Theme.Animation.whenAllowed(Theme.Animation.quickSmooth, reduceMotion: reduceMotion), value: offset)
    }
}
