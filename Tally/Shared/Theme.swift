import SwiftUI

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    init(light: Color, dark: Color) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(dark) : NSColor(light) })
        #else
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
        #endif
    }

    init(lightHex: UInt, darkHex: UInt) {
        self.init(light: Color(hex: lightHex), dark: Color(hex: darkHex))
    }
}

enum Theme {
    // MARK: Layout

    enum Layout {
        /// Rows and sentences get hard to follow when they run wider than this.
        static let contentWidth: CGFloat = 760
        #if os(macOS)
        static let margin: CGFloat = 32
        #else
        static let margin: CGFloat = 16
        #endif
    }

    // MARK: Spacing

    enum Spacing {
        /// Between a title and what it belongs to.
        static let near: CGFloat = 8
        /// Between things in the same group.
        static let row: CGFloat = 12
        /// Inside a panel.
        static let panel: CGFloat = 16
        /// Between groups.
        static let section: CGFloat = 36
    }

    enum Radius {
        static let field: CGFloat = 8
        static let panel: CGFloat = 14
    }

    // MARK: Animation

    enum Animation {
        static let quick: Double = 0.20
        static let standard: Double = 0.40

        static func tally(_ duration: Double) -> SwiftUI.Animation {
            .timingCurve(0.22, 1, 0.36, 1, duration: duration)
        }

        static var quickSmooth: SwiftUI.Animation { tally(quick) }
        static var smooth: SwiftUI.Animation { tally(standard) }

        static func whenAllowed(_ animation: SwiftUI.Animation, reduceMotion: Bool) -> SwiftUI.Animation? {
            reduceMotion ? nil : animation
        }
    }

    // MARK: Colors

    enum Colors {
        /// Behind everything.
        static let ground = Color(lightHex: 0xFFFFFF, darkHex: 0x1A1415)
        /// Behind grouped lists, such as Settings.
        static let blush = Color(lightHex: 0xFDF4F1, darkHex: 0x1A1415)
        /// A row on `blush`, or a panel that asks something on `ground`.
        static let row = Color(lightHex: 0xFFFFFF, darkHex: 0x261D1E)
        static let panel = Color(lightHex: 0xFFF0EC, darkHex: 0x2C2021)

        static let ink = Color(lightHex: 0x2A1816, darkHex: 0xF8ECE9)
        static let inkSoft = Color(lightHex: 0x735E5B, darkHex: 0xBFAAA6)
        /// The quietest text, still at least 4.5 to 1 on every ground.
        static let inkFaint = Color(lightHex: 0x806A67, darkHex: 0x9E8986)
        static let hairline = Color(light: Color(hex: 0x2A1816).opacity(0.10), dark: Color(hex: 0xF8ECE9).opacity(0.11))

        /// Coral. For strokes and fills, never for small text.
        static let coral = Color(lightHex: 0xF85F49, darkHex: 0xFF7A66)
        /// Coral dark enough to read as text or an icon.
        static let coralText = Color(lightHex: 0xC93A26, darkHex: 0xFF8B79)
        /// What goes on top of coral.
        static let onCoral = Color(hex: 0x3A0F09)

        /// The icon of a business Tally has no colour for.
        static let plainIcon = Color(lightHex: 0xF3E7E4, darkHex: 0x3B2D2E)

        static let destructive = Color(lightHex: 0xC0202B, darkHex: 0xFF8088)
        static let warning = Color(lightHex: 0x9A5A00, darkHex: 0xF2B45C)
    }

    // MARK: Typography

    /// Titles and money are in heavy rounded type, Tally's own voice.
    /// Everything else is the system font in its own text styles.
    enum Typography {
        static func money(_ style: Font.TextStyle = .body, _ weight: Font.Weight = .bold) -> Font {
            .system(style, design: .rounded, weight: weight).monospacedDigit()
        }

        #if os(macOS)
        /// The second line of a row. The Mac's own subheadline is tiny.
        static let detail = Font.callout
        static let total = Font.system(size: 44, weight: .heavy, design: .rounded)
        static let pageTitle = Font.system(size: 28, weight: .heavy, design: .rounded)
        #else
        static let detail = Font.subheadline
        static let total = Font.system(.largeTitle, design: .rounded, weight: .heavy)
        static let pageTitle = Font.system(.title, design: .rounded, weight: .heavy)
        #endif
        static let welcome = Font.system(.largeTitle, design: .rounded, weight: .heavy)
        static let sectionTitle = Font.system(.title3, design: .rounded, weight: .bold)

        #if os(iOS)
        /// Titles in the system bars, which SwiftUI can't set a font on.
        @MainActor static func applyToBars() {
            let bar = UINavigationBar.appearance()
            // Any larger and "Subscriptions" is cut off at the biggest text sizes.
            bar.largeTitleTextAttributes = [.font: barFont(.largeTitle, size: 34, .heavy, upTo: 50)]
            bar.titleTextAttributes = [.font: barFont(.headline, size: 17, .bold, upTo: 24)]
        }

        private static func barFont(_ style: UIFont.TextStyle, size: CGFloat, _ weight: UIFont.Weight, upTo limit: CGFloat) -> UIFont {
            let plain = UIFont.systemFont(ofSize: size, weight: weight)
            let rounded = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
            return UIFontMetrics(forTextStyle: style).scaledFont(for: rounded, maximumPointSize: limit)
        }
        #endif
    }
}
