import SwiftUI
import TallyCore
import TallyLibrary

/// Where Tally looks, how each place is doing, and what it decided to leave out.
struct SourcesView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsAllSkipped = false

    var body: some View {
        let sources = store.library.sources
        Form {
            if sources.isEmpty == false {
                Section { ForEach(sources) { SourceRow(source: $0) } }.listRowBackground(Theme.Colors.row)
            }
            Section {
                add("Email", detail: "Receipts, trials, price rises and cancellations", icon: "envelope") { navigator.sheet = .mail }
                if sources.contains(where: { $0.kind == .bank }) == false {
                    add("Bank", detail: "Every charge as it lands, read-only", icon: "building.columns") { navigator.sheet = .bank }
                }
                add("Bank file", detail: "CSV, Excel, OFX or QFX from your bank’s site", icon: "doc") { navigator.isPickingFile = true }
            } header: {
                FormTitle(sources.isEmpty ? "Connect a source" : "Add another")
            }
            .listRowBackground(Theme.Colors.row)
            if store.library.leftOut.isEmpty == false { skipped }
        }
        .formStyle(.grouped)
        .grouped()
        #if os(iOS)
        .refreshable { store.update() }
        #endif
    }

    private func add(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SourceLabel(title: title, icon: icon) { Text(detail).foregroundStyle(Theme.Colors.inkSoft) }
        }
        .buttonStyle(.plain)
    }

    private var skipped: some View {
        let all = store.library.leftOut
        let shown = showsAllSkipped || all.count <= 7 ? all : Array(all.prefix(6))
        return Section {
            ForEach(shown) { item in
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name).foregroundStyle(Theme.Colors.ink)
                        Text("\(item.reason), \(item.chargeCount) charges").font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                    }
                    .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Add") { Task { await store.keep(item) } }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.Colors.coralText)
                        .help("It’s a subscription")
                        .accessibilityLabel("\(item.name) is a subscription")
                }
            }
            if shown.count < all.count { Button("Show all \(all.count)") { showsAllSkipped = true }.buttonStyle(.borderless).foregroundStyle(Theme.Colors.coralText) }
        } header: {
            FormTitle("Regular spending Tally left out")
        }
        .listRowBackground(Theme.Colors.row)
    }
}

/// An icon, a name and a line about it. Large text goes under the icon.
private struct SourceLabel<Detail: View>: View {
    let title: String
    let icon: String
    var tint = Theme.Colors.coralText
    @ViewBuilder let detail: Detail
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Image(systemName: icon).font(.title3).foregroundStyle(tint).frame(minWidth: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.Colors.ink).lineLimit(textSize.isAccessibilitySize ? nil : 1).truncationMode(.middle)
                detail.font(Theme.Typography.detail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .contentShape(.rect)
    }
}

private struct SourceRow: View {
    let source: Source
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var isRemoving = false

    var body: some View {
        let activity = store.activity[source.id]
        // With large text the menu sits beside the icon, above the words.
        let layout = textSize.isAccessibilitySize ? AnyLayout(ZStackLayout(alignment: .topTrailing)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            SourceLabel(title: source.name, icon: icon, tint: source.problem == nil ? Theme.Colors.coralText : Theme.Colors.destructive) {
                if let activity {
                    Text(activity.text).monospacedDigit().foregroundStyle(Theme.Colors.inkSoft)
                    ProgressView(value: activity.fraction).progressViewStyle(.linear).tint(Theme.Colors.coral).frame(maxWidth: 320)
                } else if let problem = source.problem {
                    Text(problem).foregroundStyle(Theme.Colors.destructive).fixedSize(horizontal: false, vertical: true)
                    Button("Reconnect") { reconnect() }.buttonStyle(.borderless).foregroundStyle(Theme.Colors.coralText)
                } else {
                    Text(detail).foregroundStyle(Theme.Colors.inkSoft)
                }
            }
            Menu {
                if source.kind != .file { Button("Update now", systemImage: "arrow.clockwise") { store.update([source.id]) } }
                Button("Remove", systemImage: "trash", role: .destructive) { isRemoving = true }
            } label: {
                Image(systemName: "ellipsis").frame(minWidth: 36, minHeight: 36).contentShape(.rect)
            }
            .accessibilityLabel("Options for \(source.name)")
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .foregroundStyle(Theme.Colors.inkSoft)
            .fixedSize()
            .confirmationDialog("Remove \(source.name)?", isPresented: $isRemoving, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { store.removeSource(source.id) }
            } message: {
                Text("Subscriptions found only here go too, unless you confirmed or edited them.")
            }
        }
    }

    private func reconnect() {
        switch source.kind {
        case let .mail(host, address): navigator.sheet = .reconnectMail(host: host, address: address)
        case .bank: navigator.sheet = .bank
        case .file: navigator.isPickingFile = true
        }
    }

    private var icon: String {
        switch source.kind {
        case .mail: "envelope"
        case .bank: "building.columns"
        case .file: "doc"
        }
    }

    /// "312 charges since Jan 2025 on Everyday card".
    private var detail: String {
        var text = switch source.kind {
        case .mail: "\(source.mail.count.formatted()) billing \(source.mail.count == 1 ? "email" : "emails")"
        case .bank, .file: "\(source.charges.count.formatted()) \(source.charges.count == 1 ? "charge" : "charges")"
        }
        if let first = source.charges.map(\.day).min() ?? source.mail.map(\.day).min() {
            text += " since \(first.date().formatted(.dateTime.month(.abbreviated).year()))"
        }
        if source.kind == .file, let last = source.charges.map(\.day).max() { text += ", up to \(last.date().formatted(date: .abbreviated, time: .omitted))" }
        if source.accounts.isEmpty == false { text += " on \(source.accounts.formatted(.list(type: .and)))" }
        return text
    }
}
