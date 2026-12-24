import SwiftUI
import TallyCore
import TallyLibrary

// The old look, for screens that haven't moved to the new one yet. Nothing new
// belongs here, and the file goes with the last of them.
// swiftlint:disable file_length identifier_name

extension Color {
    /// OKLCH → sRGB. The Tally design system is authored in `oklch()`; this
    /// reproduces those values exactly (and lets the monogram tiles tint by an
    /// arbitrary hue), since SwiftUI has no native OKLCH support.
    ///
    /// - Parameters:
    ///   - l: perceptual lightness, 0…1
    ///   - c: chroma (~0…0.4)
    ///   - h: hue in degrees, 0…360
    init(oklchL l: Double, c: Double, h: Double, opacity: Double = 1) {
        let hr = h * .pi / 180
        let a = c * cos(hr)
        let b = c * sin(hr)

        // OKLab → LMS (cubed)
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b
        let lc = l_ * l_ * l_
        let mc = m_ * m_ * m_
        let sc = s_ * s_ * s_

        // LMS → linear sRGB
        let r = 4.0767416621 * lc - 3.3077115913 * mc + 0.2309699292 * sc
        let g = -1.2684380046 * lc + 2.6097574011 * mc - 0.3413193965 * sc
        let bl = -0.0041960863 * lc - 0.7034186147 * mc + 1.7076147010 * sc

        func gamma(_ value: Double) -> Double {
            let v = min(max(value, 0), 1)
            return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        }

        self.init(.sRGB, red: gamma(r), green: gamma(g), blue: gamma(bl), opacity: opacity)
    }

    /// Adaptive OKLCH color (light value, dark value).
    static func oklch(
        light: (l: Double, c: Double, h: Double),
        dark: (l: Double, c: Double, h: Double),
        opacity: Double = 1
    ) -> Color {
        Color(
            light: Color(oklchL: light.l, c: light.c, h: light.h, opacity: opacity),
            dark: Color(oklchL: dark.l, c: dark.c, h: dark.h, opacity: opacity)
        )
    }

    /// Warm translucent ink, used for the design's `rgba(...)` hairlines.
    fileprivate static func warmAlpha(
        lightRGB: (Double, Double, Double), lightA: Double,
        darkRGB: (Double, Double, Double), darkA: Double
    ) -> Color {
        Color(
            light: Color(.sRGB, red: lightRGB.0 / 255, green: lightRGB.1 / 255, blue: lightRGB.2 / 255, opacity: lightA),
            dark: Color(.sRGB, red: darkRGB.0 / 255, green: darkRGB.1 / 255, blue: darkRGB.2 / 255, opacity: darkA)
        )
    }
}

extension Theme.Layout {
    static let navigationRailWidth: CGFloat = 232
    static let contentMaxWidth: CGFloat = 920
}

extension Theme.Spacing {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24

    static let gap: CGFloat = 18         // gap between stacked sections
    static let cardPad: CGFloat = 22     // card inner padding
}

extension Theme.Radius {
    static let sm: CGFloat = 12
    static let md: CGFloat = 16

    static let card: CGFloat = 24        // --r-card (soft)
    static let small: CGFloat = 16       // --r-sm (soft)
}

extension Theme.Animation {
    static let progress: Double = 0.80
    static var progressSmooth: SwiftUI.Animation { tally(progress) }
    static var quickSpring: SwiftUI.Animation { .spring(response: 0.22, dampingFraction: 1.0) }
}

extension Theme.Colors {
    // Surfaces
    static let bg = Color(lightHex: 0xFDFBF8, darkHex: 0x1D1A17)          // --window
    static let bgCard = Color(lightHex: 0xFFFFFF, darkHex: 0x25201D)       // --surface
    static let bgElevated = Color(lightHex: 0xF6F0E9, darkHex: 0x171311)   // --sidebar
    static let bgInset = Color(lightHex: 0xF8F3EC, darkHex: 0x201B18)      // --surface-2

    // Text
    static let textPrimary = Color(lightHex: 0x221C16, darkHex: 0xF3ECE3)
    static let textSecondary = Color(lightHex: 0x6B6055, darkHex: 0xB5A99C)
    /// The quietest text, still at least 4 to 1 against the window.
    static let textTertiary = Color(lightHex: 0x7E7162, darkHex: 0x958A7C)

    // Hairlines (warm translucent — matches the design's rgba borders)
    static let border = Color.warmAlpha(
        lightRGB: (60, 40, 24), lightA: 0.10,
        darkRGB: (255, 240, 225), darkA: 0.09
    )
    static let borderStrong = Color.warmAlpha(
        lightRGB: (60, 40, 24), lightA: 0.16,
        darkRGB: (255, 240, 225), darkA: 0.16
    )

    // Coral ember accent
    static let accent = Color.oklch(light: (0.67, 0.16, 32), dark: (0.75, 0.14, 35))
    static let accent2 = Color.oklch(light: (0.71, 0.15, 38), dark: (0.78, 0.13, 42))
    static let accentSoft = Color.oklch(light: (0.93, 0.05, 36), dark: (0.36, 0.07, 34))
    static let onAccent = Color(lightHex: 0xFFFFFF, darkHex: 0x1A120C)

    // Signal colors
    static let positive = Color.oklch(light: (0.55, 0.13, 150), dark: (0.82, 0.13, 150))

    // Category tones (used for ambient backdrops / story accents)
    static let quietBlue = Color.oklch(light: (0.55, 0.12, 250), dark: (0.78, 0.10, 250))

    // Warm ambient drop shadow (matches the design's soft shadows)
    static func warmShadow(opacity: Double) -> Color {
        Color(.sRGB, red: 120 / 255, green: 70 / 255, blue: 40 / 255, opacity: opacity)
    }
}

extension Theme.Typography {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    // Headlines (sans)
    static let headline = sans(19, .bold)
    static let subheadline = sans(15, .medium)

    // Body (sans)
    static let body = sans(15, .regular)
}

/// Tally feature card — warm surface, soft generous shadow, hairline border.
struct FeatureCard: ViewModifier {
    var padding: CGFloat = Theme.Spacing.cardPad
    var radius: CGFloat = Theme.Radius.card
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.Colors.bgCard)
            )
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.Colors.border, lineWidth: 0.5)
            }
            .shadow(
                color: colorScheme == .dark
                    ? Color.black.opacity(0.55)
                    : Theme.Colors.warmShadow(opacity: 0.18),
                radius: colorScheme == .dark ? 26 : 22,
                x: 0,
                y: colorScheme == .dark ? 18 : 16
            )
    }
}

extension View {
    /// Warm card — surface fill, hairline border, soft ambient shadow.
    func featureCard(padding: CGFloat = Theme.Spacing.cardPad, radius: CGFloat = Theme.Radius.card) -> some View {
        modifier(FeatureCard(padding: padding, radius: radius))
    }
}

// MARK: - Per-service hue
//
// Deterministic 0…360 hue from a service name (stable across launches, unlike
// `String.hashValue`). Tints the letter tile
// of a business with no known brand colour.

func tallyHue(for seed: String) -> Double {
    var hash: UInt64 = 5381
    for byte in seed.lowercased().unicodeScalars.flatMap({ Array(String($0).utf8) }) {
        hash = (hash &* 33) &+ UInt64(byte)
    }
    return Double(hash % 360)
}

// MARK: - Section header (title + optional trailing link)

struct SectionHead<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Colors.textPrimary)
            Spacer(minLength: Theme.Spacing.md)
            trailing()
        }
    }
}

extension SectionHead where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

/// "See all →" style text link with a hover nudge.
struct LinkButton: View {
    let title: String
    var systemImage: String = "arrow.right"
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: hovering && !reduceMotion ? 7 : 4) {
                Text(title)
                Image(systemName: systemImage).font(.system(size: 12, weight: .bold))
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(Theme.Colors.accent)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.Animation.whenAllowed(Theme.Animation.feedbackSmooth, reduceMotion: reduceMotion), value: hovering)
    }
}

// MARK: - Badge

enum TallyBadgeKind {
    case active, soon, ended, yearly, priceUp

    var background: Color {
        switch self {
        case .active: Theme.Colors.positive.opacity(0.16)
        case .soon: Theme.Colors.accentSoft
        case .ended: Theme.Colors.textPrimary.opacity(0.08)
        case .yearly: Theme.Colors.quietBlue.opacity(0.16)
        case .priceUp: Theme.Colors.warning.opacity(0.18)
        }
    }

    var foreground: Color {
        switch self {
        case .active: Theme.Colors.positive
        case .soon: Theme.Colors.accent
        case .ended: Theme.Colors.textSecondary
        case .yearly: Theme.Colors.quietBlue
        case .priceUp: Theme.Colors.warning
        }
    }
}

struct TallyBadge: View {
    let text: String
    let kind: TallyBadgeKind

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(kind.foreground)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule(style: .continuous).fill(kind.background))
    }
}

// MARK: - Buttons

/// Full-width coral gradient button (sidebar "Add or update").
struct PrimaryGradientButton: View {
    let title: String
    var systemImage: String = "plus"
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: systemImage).font(.system(size: 15, weight: .bold))
                Text(title).font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(Theme.Colors.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.Colors.accent2, Theme.Colors.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .shadow(color: Theme.Colors.accent.opacity(hovering && !reduceMotion ? 0.5 : 0.35),
                    radius: hovering && !reduceMotion ? 14 : 9, x: 0, y: hovering && !reduceMotion ? 8 : 5)
            .offset(y: hovering && !reduceMotion ? -2 : 0)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(Theme.Animation.whenAllowed(Theme.Animation.feedbackSmooth, reduceMotion: reduceMotion), value: hovering)
    }
}

/// Compact solid coral capsule (header / nudge primary).
struct SolidAccentButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 16, weight: .bold)) }
                Text(title).font(.system(size: 13.5, weight: .bold))
            }
            .foregroundStyle(Theme.Colors.onAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Capsule(style: .continuous).fill(Theme.Colors.accent))
            .brightness(hovering && !reduceMotion ? 0.05 : 0)
            .offset(y: hovering && !reduceMotion ? -1 : 0)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(Theme.Animation.whenAllowed(Theme.Animation.feedbackSmooth, reduceMotion: reduceMotion), value: hovering)
    }
}

/// Pill action button for the detail view (Remind / Edit / Mark cancelled).
struct TallyActionButton: View {
    enum Kind { case primary, normal, danger }
    let title: String
    var systemImage: String?
    var kind: Kind = .normal
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.sm) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 14, weight: .semibold)) }
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background {
                if kind == .primary {
                    Capsule(style: .continuous).fill(Theme.Colors.accent)
                } else {
                    Capsule(style: .continuous).fill(Theme.Colors.bgCard)
                        .overlay(Capsule(style: .continuous).strokeBorder(
                            hovering && !reduceMotion ? Theme.Colors.accent.opacity(0.4) : Theme.Colors.borderStrong,
                            lineWidth: 0.5))
                }
            }
            .offset(y: hovering && !reduceMotion ? -2 : 0)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(Theme.Animation.whenAllowed(Theme.Animation.feedbackSmooth, reduceMotion: reduceMotion), value: hovering)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Theme.Colors.onAccent
        case .normal: Theme.Colors.textPrimary
        case .danger: Theme.Colors.destructive
        }
    }
}

/// Opacity + scale press feedback.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(Theme.Animation.whenAllowed(Theme.Animation.feedbackSmooth, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

// MARK: - Hover lift (cards)

struct HoverLift: ViewModifier {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && !reduceMotion ? 1.012 : 1)
            .offset(y: hovering && !reduceMotion ? -4 : 0)
            .shadow(color: hovering && !reduceMotion ? Theme.Colors.warmShadow(opacity: 0.18) : .clear,
                    radius: 18, x: 0, y: 14)
            .onHover { hovering = $0 }
            .animation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion), value: hovering)
    }
}

extension View {
    func hoverLift() -> some View { modifier(HoverLift()) }
}

// MARK: - Growing / countdown bars

/// Vertical bar that grows from 0 to `fraction` of the track height on appear.
struct GrowingBar: View {
    let fraction: CGFloat
    let isHighlighted: Bool
    var delay: Double = 0
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            VStack { Spacer(minLength: 0) }
                .frame(maxWidth: .infinity)
                .frame(height: max(2, geo.size.height * (grown || reduceMotion ? max(0.02, fraction) : 0)))
                .background(
                    LinearGradient(colors: [Theme.Colors.accent2, Theme.Colors.accent], startPoint: .top, endPoint: .bottom)
                )
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 7, style: .continuous))
                .opacity(isHighlighted ? 1 : 0.55)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear {
            guard !reduceMotion else { grown = true; return }
            withAnimation(Theme.Animation.progressSmooth.delay(delay)) { grown = true }
        }
    }
}

/// A screen's scrolling column, with the title at the top.
struct OldPage<Content: View, Trailing: View>: View {
    let title: String?
    var detail: Text?
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                if let title {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .bottom, spacing: Theme.Spacing.lg) {
                            heading(title)
                            Spacer(minLength: 0)
                            trailing
                        }
                        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                            heading(title)
                            trailing
                        }
                    }
                }
                content
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, Self.top)
            .padding(.bottom, 40)
            .frame(maxWidth: Theme.Layout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.Colors.bg)
    }

    private func heading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            // The window already shows a screen's name.
            if Screen.allCases.allSatisfy({ $0.title != title }) {
                Text(title).font(Theme.Typography.rounded(32)).kerning(-0.6).foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            detail?.font(.system(size: 14.5, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    #if os(macOS)
    private static var margin: CGFloat { 32 }
    private static var top: CGFloat { 12 }
    #else
    private static var margin: CGFloat { 18 }
    private static var top: CGFloat { 8 }
    #endif
}

extension OldPage where Trailing == EmptyView {
    init(title: String?, detail: Text? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, detail: detail, trailing: { EmptyView() }, content: content)
    }
}

/// Small grey capitals above a list.
struct GroupLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary).padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// A list of rows on one card.
    func listCard() -> some View {
        background(Theme.Colors.bgCard, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.Colors.border, lineWidth: 0.5) }
            .shadow(color: Theme.Colors.warmShadow(opacity: 0.08), radius: 14, y: 8)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 18
    var body: some View { Rectangle().fill(Theme.Colors.border).frame(height: 0.5).padding(.leading, inset) }
}

struct RoundButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                .frame(width: 36, height: 36)
                .background(Theme.Colors.bgCard, in: .circle)
                .overlay { Circle().strokeBorder(Theme.Colors.borderStrong, lineWidth: 0.5) }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}

/// A label over a control.
struct Field<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary).accessibilityHidden(true)
            content.labelsHidden().controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func fieldStyle() -> some View {
        textFieldStyle(.plain)
            .font(.system(size: 14.5))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.Colors.bgInset, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.Colors.borderStrong, lineWidth: 0.5) }
    }
}

/// The frame every sheet shares: title, content, then Cancel and one action.
struct OldSheetFrame<Content: View>: View {
    let title: String
    let action: String
    let isReady: Bool
    var isWorking = false
    let perform: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.Typography.rounded(23)).foregroundStyle(Theme.Colors.textPrimary).padding(.bottom, 20)
                .accessibilityAddTraits(.isHeader)
            #if os(macOS)
            VStack(alignment: .leading, spacing: 18) { content }
            #else
            ScrollView { VStack(alignment: .leading, spacing: 18) { content } }
            #endif
            HStack(spacing: 10) {
                Spacer()
                if isWorking { ProgressView().controlSize(.small).padding(.trailing, 6) }
                TallyActionButton(title: "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                TallyActionButton(title: action, kind: .primary, action: perform)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isReady == false || isWorking)
                    .opacity(isReady && isWorking == false ? 1 : 0.45)
            }
            .padding(.top, 26)
        }
        .padding(26)
        #if os(macOS)
        .frame(width: 540)
        #endif
        .background(Theme.Colors.bg)
        .tint(Theme.Colors.accent)
    }
}

extension Text {
    /// The paragraph under a sheet's or section's title.
    func explanation() -> some View {
        font(.system(size: 13.5)).foregroundStyle(Theme.Colors.textSecondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }
}

/// A service's logo, or its first letter, on a soft tile in its own colour.
struct ServiceTile: View {
    let name: String
    var serviceID: String?
    var size: CGFloat = 42
    @Environment(\.colorScheme) private var scheme

    init(_ plan: Plan, size: CGFloat = 42) {
        (name, serviceID, self.size) = (plan.name, plan.serviceID, size)
    }

    init(name: String, serviceID: String? = nil, size: CGFloat = 42) {
        (self.name, self.serviceID, self.size) = (name, serviceID, size)
    }

    var body: some View {
        let brand = Brand.find(name: name, serviceID: serviceID)
        let tint = brand?.tint ?? BrandTint(chroma: 0.16, hue: tallyHue(for: name))
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(tint.tile(in: scheme))
            .frame(width: size, height: size)
            .overlay {
                if let logo = brand?.logo {
                    Image("brand-\(logo)").renderingMode(.template).resizable().scaledToFit().padding(size * 0.24)
                } else {
                    Text(name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?")
                        .font(.system(size: size * 0.44, weight: .heavy, design: .rounded))
                }
            }
            .foregroundStyle(tint.mark(in: scheme))
            .accessibilityHidden(true)
    }
}

private struct Brand {
    let tint: BrandTint
    let logo: String?

    private static let all: [String: Brand] = Dictionary(uniqueKeysWithValues: brandTable.split(separator: "\n").compactMap { line in
        let fields = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count >= 2, let hex = UInt(fields[1], radix: 16) else { return nil }
        return (fields[0], Brand(tint: BrandTint(hex: hex), logo: fields.count > 2 ? fields[2] : nil))
    })

    static func find(name: String, serviceID: String?) -> Brand? {
        let catalog = ServiceCatalog.standard
        let service = serviceID.flatMap(catalog.service(id:)) ?? catalog.service(named: name)
        return service.flatMap { all[$0.name] }
    }
}

/// A brand colour kept to its hue, so every tile has the same weight and stays
/// readable in light and dark.
private struct BrandTint {
    let chroma: Double
    let hue: Double

    init(chroma: Double, hue: Double) {
        (self.chroma, self.hue) = (chroma, hue)
    }

    /// sRGB to OKLCH, the reverse of `Color(oklchL:c:h:)`.
    init(hex: UInt) {
        func linear(_ shift: UInt) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let (red, green, blue) = (linear(16), linear(8), linear(0))
        let long = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let medium = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let short = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        let a = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
        let b = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
        chroma = (a * a + b * b).squareRoot()
        hue = (atan2(b, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    private var isNeutral: Bool { chroma < 0.03 }

    func tile(in scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(oklchL: 0.32, c: isNeutral ? 0.01 : min(chroma, 0.07), h: isNeutral ? 60 : hue)
            : Color(oklchL: 0.95, c: isNeutral ? 0.008 : min(chroma, 0.05), h: isNeutral ? 60 : hue)
    }

    func mark(in scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(oklchL: isNeutral ? 0.92 : 0.8, c: isNeutral ? 0.01 : min(chroma, 0.15), h: isNeutral ? 60 : hue)
            : Color(oklchL: isNeutral ? 0.28 : 0.56, c: isNeutral ? 0.01 : min(chroma, 0.2), h: isNeutral ? 60 : hue)
    }
}
