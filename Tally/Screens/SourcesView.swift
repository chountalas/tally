import SwiftUI
import TallyCore
import TallyLibrary

/// Where Tally looks, and how each place is doing. A section of Settings.
struct SourcesSection: View {
    @Binding var sheet: Sheet?
    @Binding var isPickingFile: Bool
    @Binding var isPickingPicture: Bool
    @Environment(LibraryStore.self) private var store

    var body: some View {
        let sources = store.library.sources
        Section {
            ForEach(sources) { SourceRow(source: $0, sheet: $sheet) }
            if sources.isEmpty {
                #if os(macOS)
                add("Apple Mail", detail: "Every account you have there, no password needed", icon: "envelope.fill") { AppleMailFolder.ask() }
                #endif
                add("Email", detail: "Receipts, trials, price rises and cancellations", icon: "envelope.fill") { sheet = .mail }
                add("Bank", detail: "Every charge as it lands, read-only", icon: "building.columns.fill") { sheet = .bank }
                add("Bank file", detail: "CSV, Excel, OFX or QFX from your bank’s site", icon: "doc.fill") { isPickingFile = true }
                add("Screenshot", detail: "The Subscriptions page in your iPhone’s Settings", icon: "photo.fill") { isPickingPicture = true }
            } else {
                Menu {
                    #if os(macOS)
                    if sources.contains(where: { $0.kind == .appleMail }) == false { Button("Apple Mail", systemImage: "envelope") { AppleMailFolder.ask() } }
                    #endif
                    Button("Email", systemImage: "envelope") { sheet = .mail }
                    if sources.contains(where: { $0.kind == .bank }) == false { Button("Bank", systemImage: "building.columns") { sheet = .bank } }
                    Button("Bank file", systemImage: "doc") { isPickingFile = true }
                    Button("Screenshot", systemImage: "photo") { isPickingPicture = true }
                } label: {
                    Text("Add another…").fillsRow()
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .foregroundStyle(Theme.Colors.coralText)
                .onRowEdge()
            }
        } header: {
            FormTitle("Where Tally looks")
        }
        .listRowBackground(Theme.Colors.row)
    }

    private func add(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SourceLabel(title: title, icon: icon) { Text(detail).foregroundStyle(Theme.Colors.inkSoft) }
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// For a button that is a row of its own. On a phone the whole row answers a tap then, not only its words.
    func rowButton() -> some View {
        #if os(macOS)
        buttonStyle(.borderless)
        #else
        self
        #endif
    }

    /// The same for the label of a menu, which needs more help. The menu itself gets `onRowEdge`.
    func fillsRow() -> some View {
        #if os(macOS)
        self
        #else
        frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 11).contentShape(.rect)
        #endif
    }

    /// A Mac insets a menu's label a little, so it misses the edge the other rows share.
    /// A phone adds space around it that `fillsRow` already takes up.
    func onRowEdge() -> some View {
        #if os(macOS)
        padding(.leading, -4)
        #else
        listRowInsets(.vertical, 4)
        #endif
    }
}

/// An icon, a name and a line about it. Large text goes under the icon.
private struct SourceLabel<Detail: View>: View {
    let title: String
    let icon: String
    /// Coral, unless something is wrong.
    var tint: Color?
    @ViewBuilder let detail: Detail
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(tint == nil ? Theme.Colors.onCoral : Theme.Colors.ground)
                .frame(width: 38, height: 38)
                .background(tint ?? Theme.Colors.coral, in: .rect(cornerRadius: ServiceIcon.corner(38), style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.Typography.rowTitle).foregroundStyle(Theme.Colors.ink).lineLimit(textSize.isAccessibilitySize ? nil : 1).truncationMode(.middle)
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
    @Binding var sheet: Sheet?
    @Environment(LibraryStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var isRemoving = false

    var body: some View {
        let activity = store.activity[source.id]
        // With large text the menu sits beside the icon, above the words.
        let layout = textSize.isAccessibilitySize ? AnyLayout(ZStackLayout(alignment: .topTrailing)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            let isBroken = source.problem != nil && source.trouble != .notice
            SourceLabel(title: source.name, icon: icon, tint: isBroken ? Theme.Colors.destructive : nil) {
                if let activity {
                    Text(activity.text).monospacedDigit().foregroundStyle(Theme.Colors.inkSoft)
                    ProgressView(value: activity.fraction).progressViewStyle(.linear).tint(Theme.Colors.coral).frame(maxWidth: 320)
                } else if let problem = source.problem {
                    Text(problem).foregroundStyle(isBroken ? Theme.Colors.destructive : Theme.Colors.inkSoft).fixedSize(horizontal: false, vertical: true)
                    FixButton(source: source) { sheet = $0 }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.Colors.coralText)
                } else {
                    // Written again every minute, so "just now" doesn't stay after it stops being true.
                    TimelineView(.everyMinute) { _ in Text(detail).foregroundStyle(Theme.Colors.inkSoft) }
                }
            }
            Menu {
                if source.kind != .file { Button("Check now", systemImage: "arrow.clockwise") { store.update([source.id]) } }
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
                Text("Subscriptions found only here go too, unless you confirmed or edited them." + (source.kind.isGoogle ? " Tally on your other devices is signed out of this account too." : ""))
            }
        }
    }

    private var icon: String {
        switch source.kind {
        case .mail, .google, .appleMail: "envelope.fill"
        case .bank: "building.columns.fill"
        case .file: "doc.fill"
        }
    }

    /// "312 charges on Everyday card, checked 2 hours ago".
    private var detail: String {
        var text = switch source.kind {
        case .mail, .google, .appleMail: "\(source.mail.count.formatted()) billing \(source.mail.count == 1 ? "email" : "emails")"
        case .bank, .file: "\(source.charges.count.formatted()) \(source.charges.count == 1 ? "charge" : "charges")"
        }
        if source.accounts.isEmpty == false { text += " on \(source.accounts.formatted(.list(type: .and)))" }
        if source.kind == .file {
            if let last = source.charges.map(\.day).max() { text += ", up to \(last.date().formatted(date: .abbreviated, time: .omitted))" }
        } else if let checked = source.lastChecked {
            text += ", checked \(Date.now.timeIntervalSince(checked) < 60 ? "just now" : checked.formatted(.relative(presentation: .named)))"
        }
        return text
    }
}
