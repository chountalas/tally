import SwiftUI

/// A screen that scrolls, for the ones that aren't a plain list.
struct Page<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.section) { content }
                .frame(maxWidth: Theme.Layout.contentWidth, alignment: .leading)
                .padding(.horizontal, Theme.Layout.margin)
                .padding(.top, 12)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.Colors.ground)
    }
}

/// A title and the rows under it.
struct PageSection<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        let heading = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        VStack(alignment: .leading, spacing: Theme.Spacing.near) {
            heading {
                Text(title).font(Theme.Typography.sectionTitle).foregroundStyle(Theme.Colors.ink).accessibilityAddTraits(.isHeader)
                if isLarge == false { Spacer(minLength: Theme.Spacing.row) }
                trailing.multilineTextAlignment(isLarge ? .leading : .trailing)
            }
            content
        }
    }
}

extension PageSection where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

/// Rows with a hairline between them, for lists of plain facts. Rows with an icon don't need one.
struct Rows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Where the line starts, so it lines up with the text and not the icon.
    var inset: CGFloat = 0
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        // Not a lazy one: that stays blank when a list gets much shorter while scrolled down, as in a search.
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item).overlay(alignment: .bottom) {
                    if item.id != items.last?.id { Theme.Colors.hairline.frame(height: 1).padding(.leading, inset) }
                }
            }
        }
    }
}

/// The heading over a group of form rows. A phone's own grey is too faint on
/// blush. The Mac's is dark already.
struct FormTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        #if os(macOS)
        Text(text)
        #else
        Text(text).foregroundStyle(Theme.Colors.inkSoft)
        #endif
    }
}

extension View {
    /// The look of a grouped list or form: white rows on blush. A Mac tints the
    /// rows itself, whatever they ask for, so there the page is plain.
    func grouped() -> some View {
        #if os(macOS)
        scrollContentBackground(.hidden).background(Theme.Colors.ground)
        #else
        scrollContentBackground(.hidden).background(Theme.Colors.blush)
        #endif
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
