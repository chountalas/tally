import SwiftUI

/// A label over a control.
struct Field<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.Colors.textSecondary).accessibilityHidden(true)
            content.labelsHidden().controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func fieldStyle() -> some View {
        textFieldStyle(.plain)
            .font(.system(size: 14.5))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.Colors.bgInset, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.Colors.borderStrong, lineWidth: 0.5) }
    }
}

/// The frame every sheet shares: title, content, then Cancel and one action.
struct SheetFrame<Content: View>: View {
    let title: String
    let action: String
    let isReady: Bool
    var isWorking = false
    let perform: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.Typography.rounded(23)).foregroundStyle(Theme.Colors.textPrimary).padding(.bottom, 20)
                .accessibilityAddTraits(.isHeader)
            #if os(macOS)
            VStack(alignment: .leading, spacing: 18) { content }
            #else
            ScrollView { VStack(alignment: .leading, spacing: 18) { content } }
            #endif
            HStack(spacing: 10) {
                Spacer()
                if isWorking { ProgressView().controlSize(.small).padding(.trailing, 6) }
                TallyActionButton(title: "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                TallyActionButton(title: action, kind: .primary, action: perform)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isReady == false || isWorking)
                    .opacity(isReady && isWorking == false ? 1 : 0.45)
            }
            .padding(.top, 26)
        }
        .padding(26)
        #if os(macOS)
        .frame(width: 540)
        #endif
        .background(Theme.Colors.bg)
        .tint(Theme.Colors.accent)
    }
}

struct ProblemText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.Colors.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Text {
    /// The paragraph under a sheet's or section's title.
    func explanation() -> some View {
        font(.system(size: 13.5)).foregroundStyle(Theme.Colors.textSecondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }
}
