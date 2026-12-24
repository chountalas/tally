import SwiftUI

/// The first thing anyone sees: what Tally does and the ways to start.
struct WelcomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var hasOldList = OldVersion.hasList
    @State private var isErasing = false

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    CountedMonth()
                        .frame(height: max(190, space.size.height * 0.34) + space.safeAreaInsets.top)
                    ways.frame(maxWidth: 520, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 32)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden(true, for: .top)
            .ignoresSafeArea(edges: .top)
        }
        #if os(macOS)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
    }

    private var ways: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Find every subscription you’re paying for").font(.largeTitle.bold()).foregroundStyle(Theme.Colors.ink).accessibilityAddTraits(.isHeader)
                Text("Tally reads your receipts and bank charges, works out what renews, and warns you before it does.").foregroundStyle(Theme.Colors.inkSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            Button("Connect your email") { navigator.sheet = .mail }.buttonStyle(.tallyMain)
            VStack(spacing: 0) {
                way("Connect your bank", detail: "Read-only, through SimpleFIN, about $1.50 a month") { navigator.sheet = .bank }
                way("Open a bank file", detail: "Exported from your bank’s site, free") { navigator.isPickingFile = true }
                way("Type one in") { navigator.sheet = .newPlan }
                way("Look around with made-up data") { store.showSample() }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Everything stays on this device. Tally has no server and no account.")
                if hasOldList {
                    Text("This version starts fresh. It doesn’t bring over the list from your old one.")
                    Button("Delete the old list") { isErasing = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.coralText)
                        .confirmationDialog("Delete the list from your old version of Tally?", isPresented: $isErasing, titleVisibility: .visible) {
                            Button("Delete", role: .destructive, action: eraseOldList)
                        } message: {
                            Text("This can’t be undone.")
                        }
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.Colors.inkSoft)
        }
    }

    private func way(_ title: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(Theme.Colors.ink)
                    if let detail { Text(detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.Colors.inkFaint)
            }
            .padding(.vertical, 11)
            .overlay(alignment: .top) { Theme.Colors.hairline.frame(height: 1) }
        }
        .buttonStyle(.row)
    }

    private func eraseOldList() {
        do {
            try OldVersion.eraseList()
            hasOldList = false
        } catch {
            store.message = "Tally couldn’t delete the old list. \(error.localizedDescription)"
        }
    }
}

/// A month counted in strokes, with the days that charge standing taller.
private struct CountedMonth: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    private static let charges: [Int: (name: String, height: CGFloat)] = [
        3: ("Netflix", 0.62), 7: ("Spotify", 0.44), 12: ("The New York Times", 0.55), 16: ("ChatGPT", 0.7), 21: ("Disney+", 0.5), 25: ("iCloud+", 0.36), 28: ("Planet Fitness", 0.58)
    ]

    var body: some View {
        GeometryReader { space in
            let gap: CGFloat = max(16, space.size.width / 46)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<Int(space.size.width / gap) + 1, id: \.self) { index in
                    let charge = Self.charges[index % 31]
                    VStack(spacing: 6) {
                        if let charge { ServiceIcon(name: charge.name, size: 30).opacity(isDrawn ? 1 : 0) }
                        Capsule()
                            .fill(Color.white.opacity(charge == nil ? 0.5 : 0.95))
                            .frame(width: charge == nil ? 3 : 5, height: (charge.map { space.size.height * $0.height } ?? 26) * (isDrawn ? 1 : 0.2))
                    }
                    .frame(width: gap)
                    .animation(Theme.Animation.whenAllowed(Theme.Animation.smooth.delay(Double(index) * 0.012), reduceMotion: reduceMotion), value: isDrawn)
                }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .bottomLeading)
        }
        .padding(.bottom, 24)
        .background(Theme.Colors.coral)
        .clipped()
        .accessibilityHidden(true)
        .onAppear { isDrawn = true }
    }
}
