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
        static let contentWidth: CGFloat = 860
        #if os(macOS)
        static let margin: CGFloat = 36
        /// Above the first line on a colour, under the toolbar.
        static let fieldTop: CGFloat = 4
        #else
        static let margin: CGFloat = 20
        static let fieldTop: CGFloat = 8
        #endif
    }

    // MARK: Spacing

    enum Spacing {
        /// Between a title and what it belongs to.
        static let near: CGFloat = 8
        /// Between things in the same group.
        static let row: CGFloat = 12
        /// Inside a panel.
        static let panel: CGFloat = 18
        /// Between groups.
        static let section: CGFloat = 36
    }

    enum Radius {
        static let field: CGFloat = 8
        static let panel: CGFloat = 24
        /// The top of the sheet over a colour.
        static let sheet: CGFloat = 32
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
        /// A Mac's sidebar.
        static let sidebar = Color(lightHex: 0xFDF4F1, darkHex: 0x231B1C)
        /// A row on `blush`, or a panel that asks something on `ground`.
        static let row = Color(lightHex: 0xFFFFFF, darkHex: 0x261D1E)
        static let panel = Color(lightHex: 0xFFEAE4, darkHex: 0x35231F)

        static let ink = Color(lightHex: 0x2A1816, darkHex: 0xF8ECE9)
        static let inkSoft = Color(lightHex: 0x735E5B, darkHex: 0xBFAAA6)
        /// The quietest text, still at least 4.5 to 1 on every ground.
        static let inkFaint = Color(lightHex: 0x806A67, darkHex: 0x9E8986)
        static let hairline = Color(light: Color(hex: 0x2A1816).opacity(0.10), dark: Color(hex: 0xF8ECE9).opacity(0.11))

        /// Coral filling the top of a screen. A little deeper in the dark, where it is the brightest thing there.
        static let coralField = Color(lightHex: 0xF85F49, darkHex: 0xF0573F)
        /// Strokes on coral.
        static let cream = Color(hex: 0xFFF3EF)
        /// Coral. For strokes and fills, never for small text.
        static let coral = Color(lightHex: 0xF85F49, darkHex: 0xFF7A66)
        /// Coral dark enough to read as text or an icon.
        static let coralText = Color(lightHex: 0xC93A26, darkHex: 0xFF8B79)
        /// What goes on top of coral.
        static let onCoral = Color(hex: 0x3A0F09)

        /// A charge with several services, in the old strip.
        static let plainIcon = Color(lightHex: 0xF3E7E4, darkHex: 0x3B2D2E)

        /// Coral text on `ink`, which is dark when the page is light.
        static let coralOnInk = Color(lightHex: 0xFF8B79, darkHex: 0xC43722)

        static let destructive = Color(lightHex: 0xC0202B, darkHex: 0xFF8088)
        static let warning = Color(lightHex: 0x9A5A00, darkHex: 0xF2B45C)
    }

    // MARK: Typography

    /// Everything is in the system's rounded type, set once on each window with
    /// `tallyType()`. Titles and money are heavy, the rest is medium or lighter.
    enum Typography {
        static func money(_ style: Font.TextStyle = .body, _ weight: Font.Weight = .heavy) -> Font {
            .system(style, design: .rounded, weight: weight).monospacedDigit()
        }

        #if os(macOS)
        /// The second line of a row. The Mac's own subheadline is tiny.
        static let detail = Font.callout
        /// The biggest type on a screen. See `Headline`.
        static let headline: CGFloat = 76
        static let lead = Font.system(size: 16, weight: .bold, design: .rounded)
        static let total = Font.system(size: 44, weight: .heavy, design: .rounded)
        static let pageTitle = Font.system(size: 28, weight: .heavy, design: .rounded)
        static let sectionTitle = Font.system(size: 20, weight: .heavy, design: .rounded)
        /// Under a stroke: a day, a month.
        static let strokeLabel = Font.system(size: 13, weight: .heavy, design: .rounded)
        #else
        static let detail = Font.subheadline
        static let headline: CGFloat = 72
        /// The sentence under it.
        static let lead = Font.system(.body, design: .rounded, weight: .bold)
        static let total = Font.system(.largeTitle, design: .rounded, weight: .heavy)
        static let pageTitle = Font.system(.title, design: .rounded, weight: .heavy)
        static let sectionTitle = Font.system(.title2, design: .rounded, weight: .heavy)
        static let strokeLabel = Font.system(.footnote, design: .rounded, weight: .heavy)
        #endif
        static let rowTitle = Font.system(.body, design: .rounded, weight: .bold)
        static let barTitle = Font.system(.headline, design: .rounded, weight: .bold)
        static let welcome = Font.system(.largeTitle, design: .rounded, weight: .black)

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

extension View {
    /// Tally's type and accent, for the top of each window and sheet.
    func tallyType() -> some View { fontDesign(.rounded).tint(Theme.Colors.coralText) }
}
