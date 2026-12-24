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

// MARK: - Buttons

/// A flat capsule. One `main` button to a screen.
struct TallyButtonStyle: ButtonStyle {
    enum Kind { case main, plain, danger }
    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var textSize

    #if os(macOS)
    private static let height: CGFloat = 30
    private static let side: CGFloat = 14
    #else
    private static let height: CGFloat = 44
    private static let side: CGFloat = 18
    #endif

    func makeBody(configuration: Configuration) -> some View {
        // A capsule, until large text puts the label on two lines.
        let shape = RoundedRectangle(cornerRadius: Self.height / 2, style: .continuous)
        configuration.label
            .font(.system(.body, weight: .medium))
            .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
            .multilineTextAlignment(.center)
            .foregroundStyle(kind == .main ? Theme.Colors.onCoral : kind == .danger ? Theme.Colors.destructive : Theme.Colors.ink)
            .padding(.horizontal, Self.side)
            .padding(.vertical, 6)
            .frame(minHeight: Self.height)
            .background(kind == .main ? Theme.Colors.coral : Theme.Colors.ink.opacity(0.08), in: shape)
            .opacity(isEnabled ? configuration.isPressed ? 0.7 : 1 : 0.4)
            .contentShape(shape)
    }
}

extension ButtonStyle where Self == TallyButtonStyle {
    static var tallyMain: Self { Self(kind: .main) }
    static var tally: Self { Self(kind: .plain) }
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
                RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)
                    .fill(Theme.Colors.ink.opacity(configuration.isPressed ? 0.08 : isHovered ? 0.04 : 0))
                    .padding(.horizontal, -10)
            }
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == RowButtonStyle {
    static var row: Self { Self() }
}
