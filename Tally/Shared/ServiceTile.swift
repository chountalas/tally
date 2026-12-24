import SwiftUI
import TallyCore
import TallyLibrary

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
