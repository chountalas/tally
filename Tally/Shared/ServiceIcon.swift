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
        (name, serviceID, self.size) = (plan.name, plan.serviceID, size)
    }

    init(name: String, serviceID: String? = nil, size: CGFloat = 32) {
        (self.name, self.serviceID, self.size) = (name, serviceID, size)
    }

    var body: some View {
        let brand = Brand.find(name: name, serviceID: serviceID)
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        shape
            .fill(brand?.color ?? Theme.Colors.plainIcon)
            .strokeBorder(Theme.Colors.hairline, lineWidth: 0.5)
            .frame(width: size, height: size)
            .overlay {
                if let logo = brand?.logo {
                    Image("brand-\(logo)").renderingMode(.template).resizable().scaledToFit().padding(size * 0.22)
                } else {
                    Text(name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?")
                        .font(.system(size: size * 0.48, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(brand?.mark ?? Theme.Colors.inkSoft)
            .accessibilityHidden(true)
    }
}

private struct Brand {
    let color: Color
    let mark: Color
    let logo: String?

    private static let all: [String: Brand] = Dictionary(uniqueKeysWithValues: brandTable.split(separator: "\n").compactMap { line in
        let fields = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count >= 2, let hex = UInt(fields[1], radix: 16) else { return nil }
        return (fields[0], Brand(color: Color(hex: hex), mark: luminance(hex) > 0.47 ? Color(hex: 0x14100F) : .white, logo: fields.count > 2 ? fields[2] : nil))
    })

    static func find(name: String, serviceID: String?) -> Brand? {
        let catalog = ServiceCatalog.standard
        let service = serviceID.flatMap(catalog.service(id:)) ?? catalog.service(named: name)
        return service.flatMap { all[$0.name] }
    }

    /// How bright a colour looks, 0 to 1. White gets lost on the bright ones.
    private static func luminance(_ hex: UInt) -> Double {
        func linear(_ shift: UInt) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }
}
