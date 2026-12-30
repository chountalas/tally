import SwiftUI

/// The first thing anyone sees: what Tally does and the ways to start.
struct WelcomeView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var hasOldList = OldVersion.hasList
    @State private var isErasing = false

    var body: some View {
        FieldPage(field: .coral, title: "Tally") {
            Text("Find every subscription you’re paying for")
                .font(Theme.Typography.welcome)
                .tracking(-0.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Text("Tally reads your receipts and bank charges, works out what renews, and warns you before it does.")
                .font(Theme.Typography.lead)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.top, 10)
            CountedMonth()
        } content: {
            ways
        }
    }

    #if os(macOS)
    private static let buttonWidth: CGFloat = 340
    #else
    private static let buttonWidth = CGFloat.infinity
    #endif

    private var ways: some View {
        VStack(alignment: .leading, spacing: 20) {
            let picking = Button { navigator.sheet = .picker } label: { Text("Pick them from a list").frame(maxWidth: Self.buttonWidth) }
            #if os(macOS)
            Button { AppleMailFolder.ask() } label: { Text("Find them in Apple Mail").frame(maxWidth: Self.buttonWidth) }.buttonStyle(.tallyMain)
            picking.buttonStyle(.tally).padding(.top, -10)
            #else
            // A phone has no Apple Mail folder to read, so another way without a password comes first.
            if LibraryStore.googleClientID == nil { picking.buttonStyle(.tallyMain) } else {
                Button { navigator.sheet = .mail } label: { Text("Find them in Gmail").frame(maxWidth: Self.buttonWidth) }.buttonStyle(.tallyMain)
                picking.buttonStyle(.tally).padding(.top, -10)
            }
            #endif
            PageSection(title: "Other ways") {
                // Two side by side on a Mac.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 36, alignment: .topLeading)], spacing: 0) {
                    #if os(macOS)
                    WayRow(title: "Connect another mailbox", detail: LibraryStore.googleClientID == nil ? "With an app password from your mail provider" : "Sign in with Google, or use an app password", icon: "envelope.fill") { navigator.sheet = .mail }
                    #else
                    WayRow.mail { navigator.sheet = .mail }
                    #endif
                    WayRow.bank { navigator.sheet = .bank }
                    WayRow.file { navigator.isPickingFile = true }
                    WayRow.screenshot { navigator.isPickingPicture = true }
                    WayRow(title: "Look around first", detail: "With made-up data", icon: "eyes") { store.showSample() }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("No account and no server. Your list stays on this device.")
                if hasOldList {
                    Text("The list from your old version of Tally wasn’t brought over.")
                    Button("Delete the old list") { isErasing = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.coralText)
                        .confirmationDialog("Delete the old list?", isPresented: $isErasing, titleVisibility: .visible) {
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

    private func eraseOldList() {
        do {
            try OldVersion.eraseList()
            hasOldList = false
        } catch {
            store.message = "Tally couldn’t delete the old list. \(error.localizedDescription)"
        }
    }
}

/// A way to get subscriptions into Tally.
struct WayRow: View {
    let title: String
    let detail: String
    let icon: String
    let action: () -> Void

    static func appleMail(_ action: @escaping () -> Void) -> WayRow { WayRow(title: "Use Apple Mail", detail: "Every account you have there, no password needed", icon: "envelope.fill", action: action) }
    static func mail(_ action: @escaping () -> Void) -> WayRow { WayRow(title: "Connect your email", detail: "Receipts, trials and price rises", icon: "envelope.fill", action: action) }
    static func bank(_ action: @escaping () -> Void) -> WayRow {
        WayRow(title: "Connect your bank", detail: "Read-only, through SimpleFIN, about $1.50 a month", icon: "building.columns.fill", action: action)
    }
    static func file(_ action: @escaping () -> Void) -> WayRow { WayRow(title: "Open a bank file", detail: "Exported from your bank’s site, free", icon: "doc.fill", action: action) }
    static func screenshot(_ action: @escaping () -> Void) -> WayRow { WayRow(title: "Read a screenshot", detail: "The Subscriptions page in your iPhone’s Settings", icon: "photo.fill", action: action) }
    static func picking(_ action: @escaping () -> Void) -> WayRow { WayRow(title: "Pick them from a list", detail: "Tap the ones you have", icon: "square.grid.3x3.fill", action: action) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.Colors.coralText)
                    .frame(width: 46, height: 46)
                    .background(Theme.Colors.panel, in: .rect(cornerRadius: ServiceIcon.corner(46), style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Theme.Typography.rowTitle).foregroundStyle(Theme.Colors.ink)
                    Text(detail).font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.Colors.inkFaint)
            }
            .padding(.vertical, 8)
        }
        .buttonStyle(.row)
    }
}

/// One month counted in strokes, a stroke a day, with the days that charge standing taller.
/// They stand behind the sheet below.
private struct CountedMonth: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDrawn = false

    private static let height: CGFloat = 210
    private static let charges: [Int: (name: String, height: CGFloat)] = [
        2: ("Netflix", 0.5), 4: ("Spotify", 0.32), 6: ("Disney+", 0.72), 8: ("ChatGPT", 0.55), 10: ("iCloud+", 0.26), 12: ("The New York Times", 0.62),
        15: ("Headspace", 0.4), 18: ("Hulu", 0.66), 21: ("1Password", 0.3), 24: ("Audible", 0.52), 27: ("YouTube Premium", 0.44)
    ]

    var body: some View {
        GeometryReader { space in
            let days = min(31, Int(space.size.width / 26))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(1...max(days, 1), id: \.self) { day in
                    Group {
                        if let charge = Self.charges[day] {
                            ChargeStroke(services: [(charge.name, nil)], height: Self.height * charge.height * (isDrawn ? 1 : 0.2) + 40, iconSize: 31)
                        } else {
                            Capsule().fill(Theme.Colors.cream.opacity(0.45)).frame(width: 6, height: 70)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(Theme.Animation.whenAllowed(Theme.Animation.smooth.delay(Double(day) * 0.015), reduceMotion: reduceMotion), value: isDrawn)
                }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .bottom)
        }
        .frame(height: Self.height + 40)
        .padding(.bottom, -Theme.Radius.sheet - 24)
        .accessibilityHidden(true)
        .onAppear { isDrawn = true }
    }
}
