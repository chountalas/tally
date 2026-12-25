#if os(macOS)
import SwiftUI
import TallyCore
import TallyLibrary

/// Every subscription as a block in its own colour, as big as what it costs a month.
/// A phone has the list in this place.
struct PriceWall: View {
    let plans: [Plan]
    let currency: String
    @Environment(Navigator.self) private var navigator

    private static let height: CGFloat = 330
    private static let gap: CGFloat = 5
    /// Smaller than the smallest of these, a block has no room for its logo.
    private static let most = 14

    /// The dearest first. Blocks can only be compared in one currency.
    private var shown: [Plan] {
        let priced = plans.filter { $0.currency == currency && $0.monthlyAmount > 0 }
        return Array(priced.sorted { ($0.monthlyAmount, $1.name) > ($1.monthlyAmount, $0.name) }.prefix(Self.most))
    }

    /// One block alone compares nothing.
    var isEmpty: Bool { shown.count < 2 }

    var body: some View {
        if isEmpty == false {
            let shown = shown
            PageSection(title: "Where it goes") {
                GeometryReader { space in
                    // Cheap ones count for a bit more than they cost, or they would be slivers.
                    let sizes = shown.map { pow(max($0.monthlyAmount.doubleValue, 1), 0.75) }
                    let places = Self.places(for: sizes, in: CGSize(width: space.size.width + Self.gap, height: Self.height + Self.gap))
                    ForEach(Array(zip(shown, places)), id: \.0.id) { plan, place in
                        Button { navigator.planID = plan.id } label: { PriceBlock(plan: plan, size: CGSize(width: place.width - Self.gap, height: place.height - Self.gap)) }
                            .buttonStyle(BlockButtonStyle())
                            .offset(x: place.minX, y: place.minY)
                    }
                }
                .frame(height: Self.height)
            }
        }
    }

    /// Fills the space row by row, each row kept as close to square blocks as it gets. The biggest come first.
    static func places(for sizes: [Double], in space: CGSize) -> [CGRect] {
        let scale = Double(space.width * space.height) / max(sizes.reduce(0, +), 0.01)
        var left = CGRect(origin: .zero, size: space)
        var rest = sizes.map { $0 * scale }[...]
        var places: [CGRect] = []
        /// How far from square the worst block is when these share one row.
        func stretch(_ row: ArraySlice<Double>, along side: Double) -> Double {
            let depth = row.reduce(0, +) / side
            return row.map { max(depth * depth / $0, $0 / (depth * depth)) }.max() ?? 1
        }
        while rest.isEmpty == false {
            let side = Double(min(left.width, left.height))
            var count = 1
            while count < rest.count, stretch(rest.prefix(count + 1), along: side) <= stretch(rest.prefix(count), along: side) { count += 1 }
            let row = rest.prefix(count)
            let depth = row.reduce(0, +) / side
            var start = 0.0
            for area in row {
                let length = area / depth
                places.append(
                    left.width >= left.height
                        ? CGRect(x: left.minX, y: left.minY + start, width: depth, height: length)
                        : CGRect(x: left.minX + start, y: left.minY, width: length, height: depth)
                )
                start += length
            }
            left = left.width >= left.height
                ? CGRect(x: left.minX + depth, y: left.minY, width: left.width - depth, height: left.height)
                : CGRect(x: left.minX, y: left.minY + depth, width: left.width, height: left.height - depth)
            rest = rest.dropFirst(count)
        }
        return places
    }
}

private struct PriceBlock: View {
    let plan: Plan
    let size: CGSize

    var body: some View {
        let field = Field.of(plan)
        let isBig = size.width > 150 && size.height > 150
        let hasPrice = size.width > 74 && size.height > 74
        let hasName = size.width > 104 && size.height > 100
        let side = max(min(size.width, size.height), 0)
        VStack(alignment: hasPrice ? .leading : .center, spacing: 0) {
            ServiceMark(plan, size: isBig ? 40 : min(24, side * 0.6)).foregroundStyle(field.mark)
            if hasPrice {
                Spacer(minLength: 0)
                if hasName { Text(plan.name).font(.system(size: 14, weight: .bold, design: .rounded)) }
                Text(plan.monthlyAmount.money(plan.currency)).font(.system(size: isBig ? 32 : 18, weight: .black, design: .rounded).monospacedDigit())
            }
        }
        .foregroundStyle(field.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(isBig ? 16 : min(12, side * 0.15))
        .frame(width: max(size.width, 0), height: max(size.height, 0), alignment: hasPrice ? .leading : .center)
        .background(field.fill, in: .rect(cornerRadius: min(18, side * 0.3), style: .continuous))
        .help("\(plan.name), \(plan.monthlyAmount.money(plan.currency)) a month")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(plan.name), \(plan.monthlyAmount.money(plan.currency)) a month")
    }
}

private struct BlockButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(isHovered ? 0.05 : 0)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && reduceMotion == false ? 0.98 : 1)
            .animation(Theme.Animation.whenAllowed(.easeOut(duration: 0.12), reduceMotion: reduceMotion), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
#endif
