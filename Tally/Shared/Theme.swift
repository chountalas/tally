import SwiftUI

// MARK: - Color Helpers

private extension Color {
    /// Creates a color that adapts between light and dark mode.
    init(lightHex: UInt, darkHex: UInt) {
        self.init(light: Color(hex: lightHex), dark: Color(hex: darkHex))
    }

    init(light: Color, dark: Color) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
                ? NSColor(dark)
                : NSColor(light)
        })
        #else
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(dark)
                : UIColor(light)
        })
        #endif
    }

    init(hex: UInt) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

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

enum Theme {

    // MARK: - Layout

    enum Layout {
        static let navigationRailWidth: CGFloat = 232
        static let contentMaxWidth: CGFloat = 920
    }

    // MARK: - Spacing

    // swiftlint:disable identifier_name
    enum Spacing {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24

        static let gap: CGFloat = 18         // gap between stacked sections
        static let cardPad: CGFloat = 22     // card inner padding
    }
    // swiftlint:enable identifier_name

    // MARK: - Corner Radius

    // swiftlint:disable identifier_name
    enum Radius {
        static let sm: CGFloat = 12
        static let md: CGFloat = 16

        static let card: CGFloat = 24        // --r-card (soft)
        static let small: CGFloat = 16       // --r-sm (soft)
    }
    // swiftlint:enable identifier_name

    // MARK: - Animation

    enum Animation {
        static let feedback: Double = 0.16
        static let quick: Double = 0.20
        static let standard: Double = 0.40   // design --dur (.42), kept ≤ 0.40 cap
        static let progress: Double = 0.80   // bar grow / fill

        static func tally(_ duration: Double) -> SwiftUI.Animation {
            .timingCurve(0.22, 1, 0.36, 1, duration: duration)
        }

        static var feedbackSmooth: SwiftUI.Animation { tally(feedback) }
        static var quickSmooth: SwiftUI.Animation { tally(quick) }
        static var smooth: SwiftUI.Animation { tally(standard) }
        static var progressSmooth: SwiftUI.Animation { tally(progress) }

        static var quickSpring: SwiftUI.Animation { .spring(response: 0.22, dampingFraction: 1.0) }

        static func whenAllowed(
            _ animation: SwiftUI.Animation,
            reduceMotion: Bool
        ) -> SwiftUI.Animation? {
            reduceMotion ? nil : animation
        }
    }

    // MARK: - Colors

    // swiftlint:disable identifier_name
    enum Colors {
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
        static let destructive = Color.oklch(light: (0.58, 0.18, 25), dark: (0.72, 0.16, 27))
        static let warning = Color.oklch(light: (0.62, 0.14, 55), dark: (0.82, 0.12, 60))
        static let positive = Color.oklch(light: (0.55, 0.13, 150), dark: (0.82, 0.13, 150))

        // Category tones (used for ambient backdrops / story accents)
        static let quietBlue = Color.oklch(light: (0.55, 0.12, 250), dark: (0.78, 0.10, 250))

        // Warm ambient drop shadow (matches the design's soft shadows)
        static func warmShadow(opacity: Double) -> Color {
            Color(.sRGB, red: 120 / 255, green: 70 / 255, blue: 40 / 255, opacity: opacity)
        }
    }
    // swiftlint:enable identifier_name

    // MARK: - Typography

    enum Typography {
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
}

// MARK: - Surfaces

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
