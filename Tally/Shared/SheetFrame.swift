import SwiftUI

/// A form as a rounded sheet under a coloured top that says what it is about.
struct FormPage<Top: View, Content: View>: View {
    var field = Field.coral
    @ViewBuilder let top: Top
    @ViewBuilder let content: Content
    @Environment(\.verticalSizeClass) private var height

    #if os(macOS)
    private static var side: CGFloat { 24 }
    private static var above: CGFloat { 24 }
    #else
    private static var side: CGFloat { Theme.Layout.margin }
    private static var above: CGFloat { Theme.Layout.fieldTop }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            top
                .environment(\.field, field)
                .foregroundStyle(field.ink)
                .tint(field.ink)
                // Any larger, and with the keyboard up there is no room for the fields.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.side)
                .padding(.top, Self.above)
                .padding(.bottom, (isLow ? 6 : 22) + Theme.Radius.panel)
                .background { field.fill.ignoresSafeArea() }
            Form { content }
                .formStyle(.grouped)
                .grouped()
                .clipShape(SheetTop())
                .background { SheetGround(color: Theme.Colors.sheetGround, corner: Theme.Radius.panel) }
                .padding(.top, -Theme.Radius.panel)
        }
        .background(Theme.Colors.sheetGround.ignoresSafeArea())
    }

    /// A phone on its side.
    private var isLow: Bool { height == .compact }
}

/// Cuts rows off at a sheet's rounded top only. At the bottom they go on behind a
/// phone's tab bar, as on every other screen.
private struct SheetTop: Shape {
    func path(in rect: CGRect) -> Path {
        var rect = rect
        #if os(iOS)
        rect.size.height += 200
        #endif
        return UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.panel, topTrailingRadius: Theme.Radius.panel, style: .continuous).path(in: rect)
    }
}

/// The frame every sheet shares: a form page, Cancel, and one action.
struct SheetFrame<Top: View, Content: View>: View {
    let title: String
    var field = Field.coral
    let action: String
    let isReady: Bool
    var isWorking = false
    /// Only on a Mac.
    var width: CGFloat = 480
    /// Return in a field can call this before the form is ready, so it checks for itself.
    let perform: () -> Void
    @ViewBuilder let top: Top
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        #if os(macOS)
        // The system's own bar under a form is bluish in the dark, whatever is behind it.
        VStack(spacing: 0) {
            FormPage(field: field) { top } content: { content }
            Divider()
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.tally).keyboardShortcut(.cancelAction)
                if isWorking { ProgressView().controlSize(.small).padding(.horizontal, 16) } else {
                    Button(action, action: start).buttonStyle(.tallyMain).keyboardShortcut(.defaultAction).disabled(isReady == false)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(Theme.Colors.sheetGround)
        .frame(width: width)
        // A text field keeps Return to itself, so the main button never hears it.
        .onSubmit(perform)
        #else
        NavigationStack {
            FormPage(field: field) { top } content: { content }
                .navigationTitle(title)
                .toolbar(removing: .title)
                .toolbarTitleDisplayMode(.inline)
                .toolbarColorScheme(field.scheme, for: .navigationBar)
                .toolbar {
                    // A slot made for cancelling is only as wide as a cross.
                    ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() }.buttonStyle(.bar(on: field)) }.sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarTrailing) {
                        if isWorking { ProgressView().controlSize(.small).tint(field.ink) } else { Button(action, action: start).buttonStyle(.bar(on: field)).disabled(isReady == false) }
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
        }
        #endif
    }

    private func start() {
        #if os(iOS)
        // What went wrong shows at the end of the form, under the keyboard.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #else
        // A price still being typed only counts once its field lets go.
        NSApp.keyWindow?.makeFirstResponder(nil)
        #endif
        perform()
    }
}

/// A sheet's title on its coloured top.
struct SheetTitle: View {
    let text: String

    var body: some View { Text(text).font(Theme.Typography.pageTitle).accessibilityAddTraits(.isHeader) }
}

extension SheetFrame where Top == SheetTitle {
    /// The title itself is the top.
    init(title: String, action: String, isReady: Bool, isWorking: Bool = false, perform: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title: title, action: action, isReady: isReady, isWorking: isWorking, perform: perform, top: { SheetTitle(text: title) }, content: content)
    }
}

struct ProblemText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.destructive).fixedSize(horizontal: false, vertical: true)
    }
}

/// Numbered instructions with the page they happen on.
struct Steps: View {
    let steps: [String]
    let link: String
    let url: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(index + 1).").monospacedDigit().foregroundStyle(Theme.Colors.inkSoft)
                Text(step).foregroundStyle(Theme.Colors.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        if let url { Button(link) { openURL(url) }.rowButton().foregroundStyle(Theme.Colors.coralText) }
    }
}
