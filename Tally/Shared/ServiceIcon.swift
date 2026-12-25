import SwiftUI
import TallyCore
import TallyLibrary

/// A service the way its own app icon looks: its logo, or its first letter, on
/// its colour. A business Tally has no colour for gets a plain one.
struct ServiceIcon: View {
    let name: String
    var serviceID: String?
    let size: CGFloat

    init(_ plan: Plan, size: CGFloat = 32) {
        (name, serviceID, self.size) = (plan.name, plan.brandID, size)
    }

    init(name: String, serviceID: String? = nil, size: CGFloat = 32) {
        (self.name, self.serviceID, self.size) = (name, serviceID, size)
    }

    /// How round an icon of this size is, for what has to follow its edge.
    static func corner(_ size: CGFloat) -> CGFloat { size * 0.26 }

    var body: some View {
        let brand = Brand.find(name: name, serviceID: serviceID)
        RoundedRectangle(cornerRadius: Self.corner(size), style: .continuous)
            .fill(brand?.color ?? Field.plain.fill)
            .frame(width: size, height: size)
            .overlay { ServiceMark(name: name, serviceID: serviceID, size: size * 0.56).foregroundStyle(brand?.mark ?? Field.plain.mark) }
            .accessibilityHidden(true)
    }
}

/// Only the logo, or the first letter, in whatever colour it is given.
struct ServiceMark: View {
    let name: String
    var serviceID: String?
    let size: CGFloat

    init(_ plan: Plan, size: CGFloat) {
        (name, serviceID, self.size) = (plan.name, plan.brandID, size)
    }

    init(name: String, serviceID: String? = nil, size: CGFloat) {
        (self.name, self.serviceID, self.size) = (name, serviceID, size)
    }

    var body: some View {
        Group {
            if let logo = Brand.find(name: name, serviceID: serviceID)?.logo {
                Image(decorative: "brand-\(logo)").renderingMode(.template).resizable().scaledToFit()
            } else {
                Text(name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?")
                    .font(.system(size: size * 0.95, weight: .heavy, design: .rounded))
                    .fixedSize()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Field {
    /// The colour of a service's page.
    static func of(_ plan: Plan) -> Field { of(name: plan.name, serviceID: plan.brandID) }

    static func of(name: String, serviceID: String? = nil) -> Field { Brand.find(name: name, serviceID: serviceID)?.field ?? .plain }
}

private struct Brand {
    /// The service's colour, calmed down a little so that a screen full of them sits together.
    let color: Color
    /// The logo on it.
    let mark: Color
    let logo: String?
    let field: Field

    private static let all: [String: Brand] = Dictionary(uniqueKeysWithValues: brandTable.split(separator: "\n").compactMap { line in
        let fields = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count >= 2, let hex = UInt(fields[1], radix: 16) else { return nil }
        return (fields[0], Brand(hex: hex, logo: fields.count > 2 ? fields[2] : nil))
    })

    static func find(name: String, serviceID: String?) -> Brand? {
        let catalog = ServiceCatalog.standard
        let service = serviceID.flatMap(catalog.service(id:)) ?? catalog.service(named: name)
        return service.flatMap { all[$0.name] }
    }

    private init(hex: UInt, logo: String?) {
        let calm = Shade(hex: hex).calmed
        let mark = calm.luminance > 0.47 ? Color(hex: 0x14100F) : .white
        // Black would disappear into a dark page.
        let lifted = calm.lightness < 0.38 ? calm.with(lightness: 0.38) : calm
        self.logo = logo
        self.mark = mark
        color = Color(light: calm.color, dark: lifted.color)

        let onPage = Color(light: calm.luminance > 0.7 ? Theme.Colors.ink : calm.color, dark: calm.luminance < 0.09 ? Theme.Colors.ink : calm.color)
        let deep = Color(light: calm.luminance > 0.6 ? Theme.Colors.ink : calm.darkened(to: 0.26).color, dark: calm.luminance < 0.09 ? Theme.Colors.ink : calm.lightened(to: 0.22).color)

        // White text needs a deep colour, 4.5 to 1. A red or a blue still looks like itself a little darker.
        // A yellow or an orange doesn't, so those get dark text of their own hue.
        let fill = calm.luminance < (calm.isCool ? 0.42 : 0.24) ? calm.darkened(to: 0.183) : calm
        if fill.luminance <= 0.183 {
            let dark = fill.lightness < 0.38 ? fill.with(lightness: 0.38) : fill
            field = Field(
                fill: Color(light: fill.color, dark: dark.color), ink: .white, mark: .white, strong: .white, onStrong: Color(hex: 0x2A1816),
                // Darker than black wouldn't show.
                soft: fill.luminance < 0.05 ? .white.opacity(0.16) : .black.opacity(0.2),
                onPage: onPage, deep: deep, caret: fill.luminance < 0.09 ? Color(hex: 0x7A7A7A) : fill.darkened(to: 0.03).color, scheme: .dark
            )
        } else {
            let ink = fill.with(lightness: 0.24, chroma: min(fill.chroma, 0.07)).color
            // White wouldn't show on the palest ones.
            let soft = fill.luminance > 0.6 ? ink.opacity(0.12) : .white.opacity(0.28)
            field = Field(fill: fill.color, ink: ink, mark: mark, strong: ink, onStrong: .white, soft: soft, onPage: onPage, deep: deep, caret: fill.luminance > 0.6 ? Color(hex: 0x7A7A7A) : .white, scheme: .light)
        }
    }
}

/// A colour as the eye sees it (OKLCH), so it can be made darker or calmer without turning into another one.
private struct Shade {
    let lightness, chroma, hue: Double

    init(lightness: Double, chroma: Double, hue: Double) {
        (self.lightness, self.chroma, self.hue) = (lightness, chroma, hue)
    }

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
        self.init(lightness: 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short, chroma: hypot(a, b), hue: atan2(b, a))
    }

    func with(lightness: Double, chroma: Double? = nil) -> Shade { Shade(lightness: lightness, chroma: chroma ?? self.chroma, hue: hue) }

    func darkened(to limit: Double) -> Shade {
        var shade = self
        while shade.luminance > limit { shade = shade.with(lightness: shade.lightness - 0.01) }
        return shade
    }

    func lightened(to limit: Double) -> Shade {
        var shade = self
        while shade.luminance < limit { shade = shade.with(lightness: shade.lightness + 0.01) }
        return shade
    }

    /// No neon, a warm black for black, and a white that shows on white.
    var calmed: Shade {
        chroma < 0.02
            ? Shade(lightness: min(max(lightness, 0.24), 0.93), chroma: 0.012, hue: 0.44)
            : Shade(lightness: max(lightness, 0.24), chroma: min(chroma, 0.19), hue: hue)
    }

    /// Blue and purple.
    var isCool: Bool { chroma > 0.03 && sin(hue) < -0.15 }

    private var linear: (red: Double, green: Double, blue: Double) {
        let (a, b) = (chroma * cos(hue), chroma * sin(hue))
        let long = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let medium = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let short = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func inRange(_ value: Double) -> Double { min(max(value, 0), 1) }
        return (
            inRange(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short),
            inRange(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short),
            inRange(-0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short)
        )
    }

    /// How bright it looks, 0 to 1.
    var luminance: Double { 0.2126 * linear.red + 0.7152 * linear.green + 0.0722 * linear.blue }

    var color: Color { Color(.sRGBLinear, red: linear.red, green: linear.green, blue: linear.blue) }
}
