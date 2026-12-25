import SwiftUI
import TallyLibrary

/// One strong colour filling the top of a screen, and what can sit on it.
/// Tally's own screens are coral. A subscription's page is in its service's colour.
struct Field: Sendable {
    let fill: Color
    let ink: Color
    /// The service's logo, which keeps the colour it has on its own icon.
    let mark: Color
    /// Strokes and the main button.
    let strong: Color
    let onStrong: Color
    /// Behind a second button. Darker under white text and lighter under dark text, so its label stays easy to read.
    let soft: Color
    /// The same colour drawn on the page. Ink, when the colour is too close to the page's own.
    let onPage: Color
    /// The same again for a small logo on a faint tint of itself: deeper on a light page, brighter on a dark one.
    let deep: Color
    /// A Mac's cursor, and what lies behind selected text. So it stands out from both the fill and the text.
    let caret: Color
    /// Whether the system's own text up there should be dark or light. Nothing follows the app.
    let scheme: ColorScheme?

    static let coral = Field(
        fill: Theme.Colors.coralField, ink: Theme.Colors.onCoral, mark: Theme.Colors.onCoral, strong: Theme.Colors.cream, onStrong: Theme.Colors.onCoral,
        soft: .white.opacity(0.28), onPage: Theme.Colors.coral, deep: Theme.Colors.coralText, caret: .white, scheme: .light
    )

    /// For a business Tally has no colour for.
    static let plain = Field(
        fill: Color(lightHex: 0xFFD3C8, darkHex: 0x4B302C), ink: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3), mark: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3),
        strong: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3), onStrong: Color(lightHex: 0xFFFFFF, darkHex: 0x3A0F09),
        soft: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3).opacity(0.12), onPage: Theme.Colors.coral, deep: Theme.Colors.coralText, caret: Color(hex: 0x7A7A7A), scheme: nil
    )
}

extension EnvironmentValues {
    /// The colour a view sits on, so buttons can match it. None on the page itself.
    @Entry var field: Field?
}

/// A screen that opens on a colour, with a sheet of everything else over its lower edge.
struct FieldPage<Top: View, Content: View>: View {
    let field: Field
    let title: String
    @ViewBuilder let top: Top
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 400
    #if os(iOS)
    /// The headline has scrolled away, so the bar says the title instead.
    @State private var isPastField = false
    #endif

    private static var corner: CGFloat { Theme.Radius.sheet }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) { top }
                    .environment(\.field, field)
                    .foregroundStyle(field.ink)
                    .tint(field.ink)
                    .onPage()
                    .padding(.top, Theme.Layout.fieldTop)
                    .padding(.bottom, Self.corner + 20)
                    .background(field.fill)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                VStack(alignment: .leading, spacing: Theme.Spacing.section) { content }
                    .onPage()
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                    .background { SheetGround(color: Theme.Colors.ground, corner: Self.corner) }
                    .padding(.top, -Self.corner)
            }
        }
        // Pulled down, the page shows more of the colour. This ends before the sheet does, however short that is.
        .background {
            field.fill
                .frame(height: max(height - Self.corner, 0))
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Theme.Colors.ground)
                .ignoresSafeArea(edges: SheetGround.sides.union(.vertical))
        }
        // What scrolls up goes out of sight behind the colour, not between the buttons up there.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(field.fill, ignoresSafeAreaEdges: SheetGround.sides.union(.top)) }
        .scrollEdgeEffectHidden(true, for: .top)
        #if os(macOS)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #else
        .onScrollGeometryChange(for: Bool.self) { [height] space in
            space.contentOffset.y + space.contentInsets.top > height - Self.corner
        } action: { _, isPast in
            isPastField = isPast
        }
        .toolbarColorScheme(field.scheme, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(Theme.Typography.barTitle).foregroundStyle(field.ink).lineLimit(1).opacity(isPastField ? 1 : 0).accessibilityHidden(isPastField == false)
            }
        }
        #endif
    }
}

/// The ground of a sheet with a rounded top.
struct SheetGround: View {
    let color: Color
    let corner: CGFloat

    // On a phone held sideways it runs on past the camera, to the edges of the screen.
    // On a Mac that would put it behind the sidebar.
    #if os(macOS)
    static let sides: Edge.Set = []
    #else
    static let sides: Edge.Set = .horizontal
    #endif

    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous).fill(color).ignoresSafeArea(edges: Self.sides)
    }
}

private extension View {
    func onPage() -> some View {
        frame(maxWidth: Theme.Layout.contentWidth, alignment: .leading)
            .padding(.horizontal, Theme.Layout.margin)
            .frame(maxWidth: .infinity)
    }
}

/// The one thing a screen is about, as big as it goes: an amount or a month.
struct Headline: View {
    let text: String
    var size: CGFloat = Theme.Typography.headline
    @ScaledMetric(relativeTo: .largeTitle) private var scale = 1.0

    init(_ text: String, size: CGFloat = Theme.Typography.headline) {
        (self.text, self.size) = (text, size)
    }

    var body: some View {
        Text(text)
            .font(.system(size: size * scale, weight: .black, design: .rounded))
            .tracking(-size * 0.025)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            // The type leaves space around itself that shows at this size.
            .padding(.vertical, -size * 0.09)
            .padding(.leading, -size * 0.03)
    }
}
