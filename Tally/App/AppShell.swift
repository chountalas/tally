import SwiftUI
import TallyCore
import TallyLibrary

struct AppShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var isDropTarget = false

    var body: some View {
        @Bindable var navigator = navigator
        @Bindable var store = store

        Group {
            switch store.phase {
            case .opening:
                Color.clear
            case let .failed(reason):
                CannotOpenView(reason: reason)
            case .ready:
                if store.library.isEmpty { WelcomeView() } else { MainView() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.bg.ignoresSafeArea())
        .tint(Theme.Colors.accent)
        .overlay { if isDropTarget { DropHint() } }
        .dropDestination(for: URL.self) { urls, _ in
            guard store.phase == .ready else { return false }
            open(urls)
            return true
        } isTargeted: { isDropTarget = $0 && store.phase == .ready }
        // Starting over starts at Home, not on the screen that was open.
        .onChange(of: store.library.isEmpty) { _, isEmpty in if isEmpty { navigator.go(to: .home) } }
        .sheet(item: $navigator.sheet) { sheet in
            switch sheet {
            case .newPlan: PlanEditor(plan: nil)
            case let .editPlan(id): PlanEditor(plan: store.library.plans.first { $0.id == id })
            case .mail: ConnectMailSheet(address: "", host: nil)
            case let .reconnectMail(host, address): ConnectMailSheet(address: address, host: host)
            case .bank: ConnectBankSheet()
            }
        }
        .fileImporter(isPresented: $navigator.isPickingFile, allowedContentTypes: StatementFile.types, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { open(urls) }
        }
        .alert("Something went wrong", isPresented: Binding { store.message != nil } set: { if $0 == false { store.message = nil } }) {
            Button("OK") {}
        } message: {
            Text(store.message ?? "")
        }
    }

    private func open(_ urls: [URL]) {
        Task { await store.openStatements(urls) }
    }
}

private struct DropHint: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            .strokeBorder(Theme.Colors.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .background(Theme.Colors.accentSoft.opacity(0.85), in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay {
                Label("Drop a bank file to read it", systemImage: "arrow.down.doc")
                    .font(Theme.Typography.rounded(22))
                    .foregroundStyle(Theme.Colors.accent)
            }
            .padding(14)
            .allowsHitTesting(false)
    }
}

/// The saved list can't be read. Never replaces it without being asked.
private struct CannotOpenView: View {
    let reason: String
    @Environment(LibraryStore.self) private var store
    @State private var isConfirming = false

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 38, weight: .light)).foregroundStyle(Theme.Colors.accent)
            Text("Tally can’t open your list").font(Theme.Typography.rounded(26)).foregroundStyle(Theme.Colors.textPrimary)
            Text(reason).font(Theme.Typography.body).foregroundStyle(Theme.Colors.textSecondary).multilineTextAlignment(.center)
            TallyActionButton(title: "Erase it and start again", kind: .danger) { isConfirming = true }
                .confirmationDialog("Erase your list?", isPresented: $isConfirming, titleVisibility: .visible) {
                    Button("Erase and start again", role: .destructive) { Task { await store.eraseEverything() } }
                } message: {
                    Text("Your subscriptions, answers and connected sources on this device will be gone.")
                }
        }
        .frame(maxWidth: 420)
        .padding()
    }
}

// MARK: - Main window

#if os(macOS)
private struct MainView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            ZStack {
                if let plan = store.library.plans.first(where: { $0.id == navigator.planID }) {
                    PlanDetailView(plan: plan).id(plan.id).transition(.opacity.combined(with: .offset(y: 10)))
                } else {
                    ScreenView(screen: navigator.screen).id(navigator.screen).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Theme.Animation.whenAllowed(Theme.Animation.tally(0.28), reduceMotion: reduceMotion), value: navigator.planID)
        }
        .ignoresSafeArea(edges: .top)
    }
}

private struct Sidebar: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand.padding(.bottom, 24)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Screen.main) { screen in
                    SidebarItem(screen: screen, badge: badge(for: screen), isActive: navigator.screen == screen, namespace: selection) {
                        withAnimation(Theme.Animation.whenAllowed(Theme.Animation.quickSpring, reduceMotion: reduceMotion)) { navigator.go(to: screen) }
                    }
                }
            }
            Spacer(minLength: Theme.Spacing.lg)
            AddMenu()
            footer.padding(.top, 14)
        }
        .padding(.horizontal, 16)
        .padding(.top, 52)
        .padding(.bottom, 16)
        .frame(width: Theme.Layout.navigationRailWidth, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(Theme.Colors.bgElevated)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.Colors.border).frame(width: 0.5) }
    }

    private func badge(for screen: Screen) -> Int {
        switch screen {
        case .home: store.overview.questions.count
        case .sources: store.library.sources.count { $0.problem != nil }
        default: 0
        }
    }

    private var brand: some View {
        HStack(spacing: 11) {
            BrandMark(size: 34)
            Text("Tally").font(Theme.Typography.rounded(19)).foregroundStyle(Theme.Colors.textPrimary)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            UpdateStatus()
            Spacer(minLength: 0)
            Button { navigator.go(to: .settings) } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(navigator.screen == .settings ? Theme.Colors.accent : Theme.Colors.textTertiary)
                    .padding(6)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }
}

private struct SidebarItem: View {
    let screen: Screen
    let badge: Int
    let isActive: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: screen.icon).font(.system(size: 16, weight: .medium)).frame(width: 20)
                Text(screen.title).font(.system(size: 14.5, weight: .semibold))
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .foregroundStyle(Theme.Colors.onAccent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.Colors.accent, in: .capsule)
                        .accessibilityLabel(screen == .home ? "\(badge) to answer" : "\(badge) need attention")
                }
            }
            .foregroundStyle(isActive ? Theme.Colors.accent : isHovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background {
                let shape = RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                if isActive {
                    shape.fill(Theme.Colors.accentSoft).matchedGeometryEffect(id: "selection", in: namespace)
                } else if isHovered {
                    shape.fill(Theme.Colors.textPrimary.opacity(0.05))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
#else
private struct MainView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator

    var body: some View {
        // An open subscription belongs to the tab it was opened from.
        TabView(selection: Binding { navigator.screen } set: { navigator.go(to: $0) }) {
            ForEach(Screen.allCases) { screen in
                Tab(screen.title, systemImage: screen.icon, value: screen) {
                    NavigationStack {
                        ScreenView(screen: screen)
                            .toolbar {
                                if screen != .settings {
                                    ToolbarItem(placement: .primaryAction) { AddMenu() }
                                }
                            }
                            .navigationDestination(item: planBinding(on: screen)) { PlanPage(id: $0) }
                    }
                }
                .badge(screen == .home ? store.overview.questions.count : 0)
            }
        }
    }

    /// Only the visible tab may push the plan.
    private func planBinding(on screen: Screen) -> Binding<UUID?> {
        Binding { navigator.screen == screen ? navigator.planID : nil } set: { navigator.planID = $0 }
    }
}

/// Looks the plan up itself. A pushed page isn't rebuilt when the list changes.
private struct PlanPage: View {
    let id: UUID
    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let plan = store.library.plans.first(where: { $0.id == id }) { PlanDetailView(plan: plan) }
    }
}
#endif

private struct ScreenView: View {
    let screen: Screen

    var body: some View {
        switch screen {
        case .home: HomeView()
        case .plans: PlanListView()
        case .calendar: CalendarScreen()
        case .sources: SourcesView()
        case .settings: SettingsScreen()
        }
    }
}

// MARK: - Shared pieces

struct BrandMark: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(LinearGradient(colors: [Theme.Colors.accent2, Theme.Colors.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay {
                // Four strokes and a slash: a tally of five.
                TallyStrokes().stroke(Theme.Colors.onAccent, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round)).padding(size * 0.26)
            }
            .shadow(color: Theme.Colors.accent.opacity(0.35), radius: size * 0.3, y: size * 0.14)
            .accessibilityHidden(true)
    }
}

private struct TallyStrokes: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for index in 0..<4 {
                let x = rect.minX + rect.width * (0.08 + 0.28 * CGFloat(index))
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
            path.move(to: CGPoint(x: rect.minX - rect.width * 0.08, y: rect.maxY - rect.height * 0.18))
            path.addLine(to: CGPoint(x: rect.maxX + rect.width * 0.08, y: rect.minY + rect.height * 0.18))
        }
    }
}

/// Every way to put something into Tally, in one place.
struct AddMenu: View {
    @Environment(Navigator.self) private var navigator
    @State private var isOpen = false

    var body: some View {
        #if os(macOS)
        PrimaryGradientButton(title: "Add") { isOpen = true }
            .popover(isPresented: $isOpen, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 2) {
                    choices
                }
                .padding(8)
                .frame(width: 290)
                .background(Theme.Colors.bgCard)
            }
        #else
        Menu {
            Button("Type one in", systemImage: "square.and.pencil") { navigator.sheet = .newPlan }
            Button("Connect email", systemImage: "envelope") { navigator.sheet = .mail }
            Button("Connect your bank", systemImage: "building.columns") { navigator.sheet = .bank }
            Button("Open a bank file", systemImage: "doc") { navigator.isPickingFile = true }
        } label: {
            Label("Add", systemImage: "plus")
        }
        #endif
    }

    @ViewBuilder
    private var choices: some View {
        AddChoice(icon: "envelope", title: "Connect email", detail: "Finds receipts and renewals") { pick { navigator.sheet = .mail } }
        AddChoice(icon: "building.columns", title: "Connect your bank", detail: "Read-only, through SimpleFIN") { pick { navigator.sheet = .bank } }
        AddChoice(icon: "doc", title: "Open a bank file", detail: "CSV, Excel, OFX or QFX") { pick { navigator.isPickingFile = true } }
        AddChoice(icon: "square.and.pencil", title: "Type one in", detail: "For anything Tally can’t see") { pick { navigator.sheet = .newPlan } }
    }

    private func pick(_ action: @escaping () -> Void) {
        isOpen = false
        action()
    }
}

private struct AddChoice: View {
    let icon: String
    let title: String
    let detail: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.Colors.accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.Colors.textPrimary)
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(isHovered ? Theme.Colors.accentSoft : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// "Updated 2 hours ago", or what is being read right now.
struct UpdateStatus: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        if store.isSample {
            Text("Sample data").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.Colors.textTertiary)
        } else if store.isUpdating {
            HStack(spacing: 7) {
                ProgressView().controlSize(.mini)
                Text("Updating…").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.Colors.textTertiary)
            }
        } else if let last = store.lastChecked {
            Button { store.update() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .bold))
                    TimelineView(.everyMinute) { _ in
                        Text(Date.now.timeIntervalSince(last) < 60 ? "Updated just now" : "Updated \(last.formatted(.relative(presentation: .named)))")
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.Colors.textTertiary)
                .lineLimit(1)
                .padding(.vertical, 4)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Check for new charges now")
        } else {
            Text("Saved on this device").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.Colors.textTertiary)
        }
    }
}
