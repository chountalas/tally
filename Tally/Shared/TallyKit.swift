import SwiftUI

// MARK: - Tally marks

/// Up to five strokes, the fifth across the other four. Each one leans and
/// starts a little differently, the way a hand draws them.
struct TallyGroup: Shape {
    var count = 5

    private static let strokes: [(x: Double, lean: Double, top: Double, bottom: Double)] = [
        (0.10, 0.02, 0.03, 0.97), (0.365, -0.015, 0, 1), (0.63, 0.025, 0.05, 0.98), (0.89, 0, 0.01, 0.95)
    ]

    func path(in rect: CGRect) -> Path {
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        return Path { path in
            for stroke in Self.strokes.prefix(count) {
                path.move(to: point(stroke.x + stroke.lean, stroke.top))
                path.addLine(to: point(stroke.x - stroke.lean, stroke.bottom))
            }
            if count >= 5 {
                path.move(to: point(-0.10, 0.76))
                path.addLine(to: point(1.10, 0.22))
            }
        }
    }
}

/// A number of times, counted in fives.
struct TallyMarks: View {
    let count: Int
    var height: CGFloat = 20

    /// More than this is quicker to read as a number.
    static let most = 40

    var body: some View {
        HStack(spacing: height * 0.6) {
            ForEach(0..<(count + 4) / 5, id: \.self) { group in
                let strokes = min(5, count - group * 5)
                TallyGroup(count: strokes)
                    .stroke(Theme.Colors.coral, style: StrokeStyle(lineWidth: height * 0.12, lineCap: .round))
                    .frame(width: height * 0.85, height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A stroke that carries the icon of whoever charges, like a sign on a stick.
/// The taller it is, the more it takes.
struct ChargeStroke: View {
    typealias Service = (name: String, id: String?)

    let services: [Service]
    let height: CGFloat
    let iconSize: CGFloat
    /// What its page grows out of, when it opens one.
    var id: String?

    private static let rim: CGFloat = 2.5
    /// How much of the second icon the first one covers.
    private static let overlap: CGFloat = 0.4

    /// What the icons add to the stroke's height.
    static func top(of count: Int, iconSize: CGFloat) -> CGFloat {
        let one = iconSize + 2 * rim
        return count > 1 ? 2 * one - overlap * iconSize : one
    }

    var body: some View {
        VStack(spacing: -1) {
            VStack(spacing: -iconSize * Self.overlap) {
                ForEach(services.indices.prefix(services.count > 2 ? 1 : 2), id: \.self) { index in
                    let icon = rimmed { ServiceIcon(name: services[index].name, serviceID: services[index].id, size: iconSize) }
                    if let id { icon.growsIntoPage(id, corner: ServiceIcon.corner(iconSize) + Self.rim) } else { icon }
                }
                if services.count > 2 {
                    rimmed {
                        Text("+\(services.count - 1)").font(.system(size: max(iconSize * 0.48, 10), weight: .heavy, design: .rounded)).foregroundStyle(Theme.Colors.onCoral).frame(width: iconSize, height: iconSize)
                    }
                }
            }
            UnevenRoundedRectangle(bottomLeadingRadius: iconSize * 0.18, bottomTrailingRadius: iconSize * 0.18, style: .continuous)
                .fill(Theme.Colors.cream)
                .frame(width: iconSize * 0.36, height: height)
        }
        .contentShape(.rect)
    }

    private func rimmed(@ViewBuilder _ icon: () -> some View) -> some View {
        icon().padding(Self.rim).background(Theme.Colors.cream, in: .rect(cornerRadius: ServiceIcon.corner(iconSize) + Self.rim, style: .continuous))
    }
}

// MARK: - Buttons

/// A flat capsule. One `main` button to a screen. On a coloured field it takes the field's colours.
struct TallyButtonStyle: ButtonStyle {
    enum Kind { case main, plain, quiet, danger }
    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.field) private var field
    @State private var isHovered = false

    #if os(macOS)
    private static let height: CGFloat = 34
    private static let side: CGFloat = 16
    #else
    private static let height: CGFloat = 50
    private static let side: CGFloat = 20
    #endif

    private var ink: Color {
        switch kind {
        case .main: field?.onStrong ?? Theme.Colors.onCoral
        case .plain, .quiet: field?.ink ?? Theme.Colors.ink
        case .danger: Theme.Colors.destructive
        }
    }

    private var fill: Color {
        if kind == .main { return field?.strong ?? Theme.Colors.coral }
        if kind == .quiet { return Theme.Colors.ground }
        return field?.soft ?? Theme.Colors.ink.opacity(0.08)
    }

    func makeBody(configuration: Configuration) -> some View {
        // A capsule, until large text puts the label on two lines.
        let shape = RoundedRectangle(cornerRadius: Self.height / 2, style: .continuous)
        configuration.label
            .font(.system(.body, design: .rounded, weight: .bold))
            .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
            .multilineTextAlignment(.center)
            .foregroundStyle(ink)
            .padding(.horizontal, Self.side)
            .padding(.vertical, 6)
            .frame(minHeight: Self.height)
            .background(fill, in: shape)
            .brightness(isHovered && isEnabled ? 0.04 : 0)
            // A press shrinks it, or fades it when motion is off.
            .opacity(isEnabled ? (configuration.isPressed && reduceMotion ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed && reduceMotion == false ? 0.96 : 1)
            .animation(Theme.Animation.whenAllowed(.easeOut(duration: 0.12), reduceMotion: reduceMotion), value: configuration.isPressed)
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == TallyButtonStyle {
    static var tallyMain: Self { Self(kind: .main) }
    static var tally: Self { Self(kind: .plain) }
    /// On a tinted panel.
    static var tallyQuiet: Self { Self(kind: .quiet) }
    static var tallyDanger: Self { Self(kind: .danger) }
}

/// Buttons side by side, or under each other when large text leaves no room.
struct ButtonRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}

/// A row that opens something. The highlight reaches past the text, so the
/// text itself stays on the page's edge.
struct RowButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.Colors.ink.opacity(configuration.isPressed ? 0.08 : isHovered ? 0.04 : 0))
                    .padding(.horizontal, -10)
            }
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == RowButtonStyle {
    static var row: Self { Self() }
}

// MARK: - Opening a page

extension EnvironmentValues {
    /// Shared by the things that open a subscription and the page they open.
    @Entry var opening: Namespace.ID?
}

extension View {
    /// On a phone, the page opened from here grows out of this. `corner` is how round it is.
    func growsIntoPage(_ id: String, corner: CGFloat) -> some View { modifier(GrowsIntoPage(id: id, corner: corner)) }
}

private struct GrowsIntoPage: ViewModifier {
    let id: String
    let corner: CGFloat
    @Environment(\.opening) private var opening

    func body(content: Content) -> some View {
        #if os(iOS)
        if let opening { content.matchedTransitionSource(id: id, in: opening) { $0.clipShape(.rect(cornerRadius: corner, style: .continuous)) } } else { content }
        #else
        content
        #endif
    }
}

// MARK: - The bar over a colour

/// A button in the bar over a field. The system's glass brightens the colour
/// behind it, and white text gets lost on that.
struct BarButtonStyle: ButtonStyle {
    let field: Field
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded, weight: .bold))
            .foregroundStyle(field.ink)
            #if os(macOS)
            .padding(.horizontal, 12)
            .frame(minWidth: 36, minHeight: 36)
            .background(field.soft, in: .capsule)
            #else
            .padding(.horizontal, 4)
            .frame(minWidth: 44, minHeight: 44)
            // The bar doesn't grow with large text. Holding it shows it big, as in any bar.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityShowsLargeContentViewer()
            #endif
            // A phone's bar offers it the width of an icon, and a longer word would stick out on both sides.
            .fixedSize()
            .contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
    }
}

extension ButtonStyle where Self == BarButtonStyle {
    static func bar(on field: Field) -> Self { Self(field: field) }
}
