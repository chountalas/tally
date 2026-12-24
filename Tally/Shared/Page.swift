import SwiftUI

/// A screen's scrolling column, with the title at the top.
struct Page<Content: View, Trailing: View>: View {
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
            Text(title).font(Theme.Typography.rounded(32)).kerning(-0.6).foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            detail?.font(.system(size: 14.5, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    #if os(macOS)
    private static var margin: CGFloat { 32 }
    private static var top: CGFloat { 44 }
    #else
    private static var margin: CGFloat { 18 }
    private static var top: CGFloat { 8 }
    #endif
}

extension Page where Trailing == EmptyView {
    init(title: String?, detail: Text? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, detail: detail, trailing: { EmptyView() }, content: content)
    }
}

extension Decimal {
    /// For drawing only. Money is never added up as a `Double`.
    var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }

    /// "$19.99", or "$2,548" for a rounded total.
    func money(_ currency: String, rounded: Bool = false) -> String {
        rounded ? formatted(.currency(code: currency).precision(.fractionLength(0))) : formatted(.currency(code: currency))
    }
}

extension [String: Decimal] {
    /// Amounts by currency: "€12.00 and £4.00".
    var listed: String {
        sorted { $0.key < $1.key }.map { $0.value.money($0.key) }.formatted(.list(type: .and))
    }

    /// "$24.00 + €9.00". Tally never guesses exchange rates.
    func sum(mainly currency: String, rounded: Bool = false) -> String {
        var others = filter { $0.value > 0 }
        let main = others.removeValue(forKey: currency) ?? 0
        let listed = others.sorted { $0.key < $1.key }.map { $0.value.money($0.key, rounded: rounded) }
        return ((main > 0 || others.isEmpty ? [main.money(currency, rounded: rounded)] : []) + listed).joined(separator: " + ")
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

    /// Runs when the person comes back from another app. On the Mac `scenePhase`
    /// stays active while another app is in front, so it can't tell.
    func onReturn(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        let name = NSApplication.didBecomeActiveNotification
        #else
        let name = UIApplication.didBecomeActiveNotification
        #endif
        return onReceive(NotificationCenter.default.publisher(for: name)) { _ in action() }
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

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
