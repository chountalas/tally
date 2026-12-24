import SwiftUI
import TallyCore
import TallyLibrary

struct AppShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @State private var isDropTarget = false

    var body: some View {
        @Bindable var navigator = navigator

        Group {
            switch store.phase {
            case .opening:
                Color.clear
            case let .failed(reason):
                CannotOpenView(reason: reason)
            case .ready:
                if store.library.isEmpty { WelcomeView().safeAreaInset(edge: .bottom, spacing: 0) { RemovedNote() } } else { MainView() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.ground.ignoresSafeArea())
        .tint(Theme.Colors.coralText)
        .overlay { if isDropTarget { DropHint() } }
        .dropDestination(for: URL.self) { urls, _ in
            guard store.phase == .ready else { return false }
            open(urls)
            return true
        } isTargeted: { isDropTarget = $0 && store.phase == .ready }
        // Starting over starts at Home, not on the screen that was open or editing something that's gone.
        .onChange(of: store.library.isEmpty) { _, isEmpty in
            guard isEmpty else { return }
            navigator.go(to: .home)
            if case .editPlan = navigator.sheet { navigator.sheet = nil }
        }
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
        .modifier(ProblemAlert())
    }

    private func open(_ urls: [URL]) {
        Task { await store.openStatements(urls) }
    }
}

/// Says what went wrong, once, where it happened: in Settings while that window is in use, otherwise in the main one.
struct ProblemAlert: ViewModifier {
    var isInSettings = false
    @Environment(LibraryStore.self) private var store
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: store.message != nil && Navigator.shared.isUsingSettings == isInSettings, initial: true) { _, isMine in
                guard isMine else { return }
                (message, store.message) = (store.message, nil)
            }
            .alert("Something went wrong", isPresented: Binding { message != nil } set: { if $0 == false { message = nil } }) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
    }
}

private struct DropHint: View {
    var body: some View {
        Text("Drop a bank file to read it")
            .font(Theme.Typography.pageTitle)
            .foregroundStyle(Theme.Colors.onCoral)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.coral.opacity(0.94))
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// The saved list can't be read. Never replaces it without being asked.
private struct CannotOpenView: View {
    let reason: String
    @Environment(LibraryStore.self) private var store
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.row) {
            Text("Tally can’t open your list").font(Theme.Typography.pageTitle).foregroundStyle(Theme.Colors.ink)
            Text(reason).foregroundStyle(Theme.Colors.inkSoft)
            Button("Erase it and start again") { isConfirming = true }
                .buttonStyle(.tallyDanger)
                .padding(.top, 8)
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

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Screen?> { navigator.screen } set: { if let screen = $0 { navigator.go(to: screen) } }) {
                ForEach(Screen.main) { screen in
                    Label(screen.title, systemImage: screen.icon)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        // Clicking the row you're on goes back to its list. Selecting it again says nothing.
                        .simultaneousGesture(TapGesture().onEnded { navigator.go(to: screen) })
                        .badge(badge(for: screen))
                        .tag(screen)
                }
            }
            .safeAreaInset(edge: .bottom, alignment: .leading) {
                SettingsLink { Label("Settings", systemImage: "gearshape").contentShape(.rect) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.inkSoft)
                    .padding(18)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            NavigationStack(path: openPlan(on: navigator.screen)) {
                ScreenView(screen: navigator.screen).navigationDestination(for: UUID.self) { PlanPage(id: $0) }
            }
        }
    }

    private func badge(for screen: Screen) -> Int {
        switch screen {
        case .home: store.overview.questions.count
        case .sources: store.library.sources.count { $0.problem != nil }
        default: 0
        }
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
                    NavigationStack(path: openPlan(on: screen)) {
                        ScreenView(screen: screen).navigationDestination(for: UUID.self) { PlanPage(id: $0) }
                    }
                }
                .badge(screen == .home ? store.overview.questions.count : 0)
            }
        }
    }
}
#endif

private extension MainView {
    /// The subscription open over a screen, if any. Only the visible screen has one, and it closes when the subscription leaves the list.
    func openPlan(on screen: Screen) -> Binding<[UUID]> {
        Binding {
            guard navigator.screen == screen, let id = navigator.planID, store.library.plans.contains(where: { $0.id == id }) else { return [] }
            return [id]
        } set: { path in
            if navigator.screen == screen { navigator.planID = path.last }
        }
    }
}

/// Looks the plan up itself. A pushed page isn't rebuilt when the list changes.
private struct PlanPage: View {
    let id: UUID
    @Environment(LibraryStore.self) private var store

    var body: some View {
        if let plan = store.library.plans.first(where: { $0.id == id }) { PlanDetailView(plan: plan).id(id) }
    }
}

private struct ScreenView: View {
    let screen: Screen
    @Environment(LibraryStore.self) private var store
    #if os(macOS)
    @State private var now = Date.now
    #endif

    var body: some View {
        Group {
            switch screen {
            case .home: HomeView()
            case .plans: PlanListView()
            case .calendar: CalendarScreen()
            case .sources: SourcesView()
            case .settings: SettingsScreen()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { RemovedNote() }
        .navigationTitle(screen.title)
        #if os(macOS)
        .navigationSubtitle(store.updateStatus(at: now))
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        #else
        .toolbarTitleDisplayMode(screen == .home || screen == .calendar ? .inline : .large)
        #endif
        .toolbar {
            if screen != .settings {
                #if os(macOS)
                if store.lastChecked != nil, store.isSample == false {
                    ToolbarItem {
                        Button("Update now", systemImage: "arrow.clockwise") { store.update() }.disabled(store.isUpdating).help("Check for new charges now")
                    }
                }
                #endif
                ToolbarItem(placement: .primaryAction) { AddMenu() }
            }
        }
    }
}

// MARK: - Shared pieces

/// Every way to put something into Tally, in one place.
struct AddMenu: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Menu("Add", systemImage: "plus") {
            Button("Type one in", systemImage: "square.and.pencil") { navigator.sheet = .newPlan }
            Divider()
            Button("Connect email", systemImage: "envelope") { navigator.sheet = .mail }
            Button("Connect your bank", systemImage: "building.columns") { navigator.sheet = .bank }
            Button("Open a bank file", systemImage: "doc") { navigator.isPickingFile = true }
        }
        .menuIndicator(.hidden)
        .help("Add a subscription or a source")
    }
}

#if os(macOS)
private extension LibraryStore {
    /// "Updated 2 hours ago", or what is happening right now.
    func updateStatus(at now: Date) -> String {
        if isSample { return "Made-up data" }
        if isUpdating { return "Updating…" }
        guard let lastChecked else { return "" }
        return now.timeIntervalSince(lastChecked) < 60 ? "Updated just now" : "Updated \(lastChecked.formatted(.relative(presentation: .named)))"
    }
}
#endif
