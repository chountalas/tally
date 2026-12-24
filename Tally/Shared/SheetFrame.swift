import SwiftUI

/// The frame every sheet shares: a form, Cancel, and one action.
struct SheetFrame<Content: View>: View {
    let title: String
    let action: String
    let isReady: Bool
    var isWorking = false
    let perform: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { content }
                .formStyle(.grouped)
                .grouped()
                .navigationTitle(title)
                #if os(iOS)
                .toolbarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if isWorking { ProgressView().controlSize(.small) } else { Button(action, action: start).disabled(isReady == false) }
                    }
                }
        }
        .tint(Theme.Colors.coralText)
        #if os(macOS)
        .frame(width: 480)
        #endif
    }

    private func start() {
        #if os(iOS)
        // What went wrong shows at the end of the form, under the keyboard.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        perform()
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
        if let url { Button(link) { openURL(url) }.buttonStyle(.borderless).foregroundStyle(Theme.Colors.coralText) }
    }
}
