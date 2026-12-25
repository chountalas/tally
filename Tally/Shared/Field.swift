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
    /// The same again, deep enough for a small logo on a pale tint of itself.
    let deep: Color
    /// Whether the system's own text up there should be dark or light. Nothing follows the app.
    let scheme: ColorScheme?

    static let coral = Field(
        fill: Theme.Colors.coralField, ink: Theme.Colors.onCoral, mark: Theme.Colors.onCoral, strong: Theme.Colors.cream, onStrong: Theme.Colors.onCoral,
        soft: .white.opacity(0.28), onPage: Theme.Colors.coral, deep: Theme.Colors.coralText, scheme: .light
    )

    /// For a business Tally has no colour for.
    static let plain = Field(
        fill: Color(lightHex: 0xFFD3C8, darkHex: 0x4B302C), ink: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3), mark: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3),
        strong: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3), onStrong: Color(lightHex: 0xFFFFFF, darkHex: 0x3A0F09),
        soft: Color(lightHex: 0x3A0F09, darkHex: 0xFFE9E3).opacity(0.12), onPage: Theme.Colors.coral, deep: Theme.Colors.coralText, scheme: nil
    )
}

extension EnvironmentValues {
    /// The colour a view sits on, so buttons can match it. None on the page itself.
    @Entry var field: Field?
}
