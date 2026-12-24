import SwiftUI
import TallyCore
import TallyLibrary

/// What each of the last twelve months cost, one stroke a month.
struct PastYear: View {
    let months: [Library.Month]
    let currency: String
    @State private var pointed: Int?

    private var selected: Library.Month? { months.first { $0.id == pointed } ?? months.last }

    var body: some View {
        let highest = max(1, months.map(\.total.doubleValue).max() ?? 1)
        PageSection(title: "Past year") {
            Text("\(caption) \(Text((selected?.total ?? 0).money(currency)).font(Theme.Typography.money()).foregroundStyle(Theme.Colors.ink))").foregroundStyle(Theme.Colors.inkSoft)
        } content: {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(months) { month in
                    let isSelected = month.id == selected?.id
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(isSelected ? Theme.Colors.coral : Theme.Colors.coral.opacity(0.35))
                            .frame(width: 10, height: max(4, 96 * month.total.doubleValue / highest))
                        Text(month.start.date().formatted(.dateTime.month(.narrow))).font(.caption2.weight(isSelected ? .semibold : .regular)).foregroundStyle(isSelected ? Theme.Colors.ink : Theme.Colors.inkFaint)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(.rect)
                    .onHover { pointed = $0 ? month.id : pointed == month.id ? nil : pointed }
                    .onTapGesture { pointed = month.id }
                    .accessibilityElement()
                    .accessibilityLabel(month.start.date().formatted(.dateTime.month(.wide).year()))
                    .accessibilityValue(month.total.money(currency))
                }
            }
            .frame(height: 122)
            .padding(.top, 4)
        }
    }

    private var caption: String {
        guard let selected, selected.id != months.last?.id else { return "So far this month" }
        return selected.start.date().formatted(.dateTime.month(.wide).year())
    }
}

/// Where the money goes. The line under each category is as long as its share.
struct Categories: View {
    let shares: [Library.Share]
    let currency: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let total = max(shares.reduce(0) { $0 + $1.monthly }.doubleValue, 0.01)
        PageSection(title: "By category") {
            VStack(spacing: 0) {
                ForEach(shares) { share in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(share.category).foregroundStyle(Theme.Colors.ink).layoutPriority(1)
                        if textSize.isAccessibilitySize == false {
                            Text(share.names.joined(separator: ", ")).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkFaint).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(share.monthly.money(currency)).font(Theme.Typography.money()).foregroundStyle(Theme.Colors.ink).layoutPriority(1)
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottomLeading) {
                        GeometryReader { space in
                            Theme.Colors.hairline.frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
                            Capsule().fill(Theme.Colors.coral)
                                .frame(width: max(3, space.size.width * share.monthly.doubleValue / total), height: 3)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                                .offset(y: 1)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("\(share.category), \(share.monthly.money(currency)) a month, \(share.names.formatted(.list(type: .and)))")
                }
            }
        }
    }
}
