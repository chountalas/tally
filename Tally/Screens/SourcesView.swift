import SwiftUI
import TallyCore
import TallyLibrary

/// Where Tally looks, how each place is doing, and what it decided to leave out.
struct SourcesView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var width
    @State private var showsAllSkipped = false

    var body: some View {
        OldPage(title: "Sources", detail: Text("Where Tally looks for subscriptions")) {
            if store.library.sources.contains(where: { $0.kind != .file }) {
                TallyActionButton(title: "Update now", systemImage: "arrow.clockwise") { store.update() }.disabled(store.isUpdating).opacity(store.isUpdating ? 0.5 : 1)
            }
        } content: {
            if store.library.sources.isEmpty == false { connected }
            add
            if store.library.leftOut.isEmpty == false { skipped }
        }
    }

    private var connected: some View {
        VStack(spacing: 0) {
            ForEach(store.library.sources) { source in
                SourceRow(source: source)
                if source.id != store.library.sources.last?.id { RowDivider(inset: 74) }
            }
        }
        .listCard()
    }

    private var add: some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupLabel(store.library.sources.isEmpty ? "Connect a source" : "Add another")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                AddCard(icon: "envelope.fill", title: "Email", detail: "Receipts, trials, price rises and cancellations") { navigator.sheet = .mail }
                if store.library.sources.contains(where: { $0.kind == .bank }) == false {
                    AddCard(icon: "building.columns.fill", title: "Bank", detail: "Every charge as it lands, read-only") { navigator.sheet = .bank }
                }
                AddCard(icon: "doc.fill", title: "Bank file", detail: "CSV, Excel, OFX or QFX from your bank’s site") { navigator.isPickingFile = true }
            }
        }
    }

    private var skipped: some View {
        let all = store.library.leftOut
        let shown = showsAllSkipped ? all : Array(all.prefix(6))
        return VStack(alignment: .leading, spacing: 10) {
            GroupLabel("Regular spending Tally left out")
            LazyVStack(spacing: 0) {
                ForEach(shown) { item in
                    HStack(spacing: 14) {
                        ServiceTile(name: item.name, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                            Text("\(item.reason) · \(item.chargeCount) charges").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        LinkButton(title: width == .compact ? "Add" : "It’s a subscription", systemImage: "plus") { Task { await store.keep(item) } }
                            .fixedSize()
                            .accessibilityLabel("\(item.name) is a subscription")
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    if item.id != shown.last?.id { RowDivider(inset: 68) }
                }
            }
            .listCard()
            if all.count > 6 {
                LinkButton(title: showsAllSkipped ? "Show fewer" : "Show all \(all.count)", systemImage: showsAllSkipped ? "chevron.up" : "chevron.down") { showsAllSkipped.toggle() }
            }
        }
    }
}

private struct SourceRow: View {
    let source: Source
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var isRemoving = false

    var body: some View {
        let activity = store.activity[source.id]
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(source.problem == nil ? Theme.Colors.accent : Theme.Colors.destructive)
                .frame(width: 40, height: 40)
                .background(source.problem == nil ? Theme.Colors.accentSoft : Theme.Colors.destructive.opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(source.name).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary).lineLimit(1).truncationMode(.middle)
                if let activity {
                    Text(activity.text).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.Colors.textSecondary)
                    ProgressView(value: activity.fraction).progressViewStyle(.linear).frame(maxWidth: 320)
                } else if let problem = source.problem {
                    Text(problem).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.Colors.destructive).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(detail).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.Colors.textSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if source.problem != nil, activity == nil { TallyActionButton(title: "Reconnect") { reconnect() } }
            Menu {
                if source.kind != .file { Button("Update now", systemImage: "arrow.clockwise") { store.update([source.id]) } }
                Button("Remove", systemImage: "trash", role: .destructive) { isRemoving = true }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.Colors.textTertiary).frame(width: 32, height: 32).contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Options for \(source.name)")
            .confirmationDialog("Remove \(source.name)?", isPresented: $isRemoving, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { store.removeSource(source.id) }
            } message: {
                Text("Subscriptions found only here go too, unless you confirmed or edited them.")
            }
        }
        .padding(18)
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
        case .mail: "envelope.fill"
        case .bank: "building.columns.fill"
        case .file: "doc.fill"
        }
    }

    private var detail: String {
        var parts: [String] = []
        switch source.kind {
        case .mail: parts.append("\(source.mail.count.formatted()) billing emails")
        case .bank, .file: parts.append("\(source.charges.count.formatted()) charges")
        }
        if let first = source.charges.map(\.day).min() ?? source.mail.map(\.day).min() {
            parts.append("since \(first.date().formatted(.dateTime.month(.abbreviated).year()))")
        }
        if source.accounts.isEmpty == false { parts.append(source.accounts.formatted(.list(type: .and))) }
        if source.kind == .file, let last = source.charges.map(\.day).max() { parts.append("up to \(last.date().formatted(date: .abbreviated, time: .omitted))") }
        return parts.joined(separator: " · ")
    }
}

private struct AddCard: View {
    let icon: String
    let title: String
    let detail: String
    let action: () -> Void
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.Colors.accent).frame(height: 22)
                Text(title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.Colors.textSecondary).multilineTextAlignment(.leading).lineLimit(2, reservesSpace: width != .compact)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .listCard()
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
    }
}
