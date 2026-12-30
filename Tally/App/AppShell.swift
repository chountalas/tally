import SwiftUI
import TallyCore
import TallyLibrary

struct AppShell: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.undoManager) private var undo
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
        .tallyType()
        .overlay { if store.pictureReadings.isEmpty == false { ReadingNote() } }
        .overlay { if isDropTarget { DropHint() } }
        .dropDestination(for: URL.self) { urls, _ in
            guard store.phase == .ready else { return false }
            open(urls)
            return true
        } isTargeted: { isDropTarget = $0 && store.phase == .ready }
        .onChange(of: undo, initial: true) { store.undo = undo }
        // Starting over starts at Home, not on the screen that was open or editing something that's gone.
        .onChange(of: store.library.isEmpty) { _, isEmpty in
            guard isEmpty else { return }
            navigator.go(to: .home)
            navigator.month = 0
            if case .editPlan = navigator.sheet { navigator.sheet = nil }
        }
        .sheet(item: $navigator.sheet, onDismiss: navigator.sheetClosed) { SheetContent(sheet: $0) }
        .fileImporter(isPresented: $navigator.isPickingFile, allowedContentTypes: StatementFile.types, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { open(urls) }
        }
        .screenshotPicker(isPresented: $navigator.isPickingPicture)
        .modifier(ProblemAlert())
    }

    private func open(_ urls: [URL]) {
        Task { await store.openStatements(urls) }
    }
}

struct SheetContent: View {
    let sheet: Sheet
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Group {
            switch sheet {
            case let .newPlan(name): PlanEditor(plan: nil, name: name)
            case let .editPlan(id): PlanEditor(plan: store.library.plans.first { $0.id == id })
            case .picker: ServicePicker()
            case let .seen(found, unread): ServicePicker(seen: found, unread: unread)
            case .mail: ConnectMailSheet(address: "", host: nil)
            case let .reconnectMail(host, address): ConnectMailSheet(address: address, host: host)
            case .bank: ConnectBankSheet()
            }
        }
        .tallyType()
    }
}

/// Says what went wrong, once, where it happened: in Settings while that window is in use, otherwise in the main one.
struct ProblemAlert: ViewModifier {
    var isInSettings = false
    @Environment(LibraryStore.self) private var store
    @State private var message: String?

    /// One waits until the one before it is closed, and a sheet too.
    private var isNext: Bool {
        message == nil && store.message != nil && Navigator.shared.isUsingSettings == isInSettings && (isInSettings || Navigator.shared.hasSheet == false)
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isNext, initial: true) { _, isNext in
                guard isNext else { return }
                (message, store.message) = (store.message, nil)
            }
            .onChange(of: message != nil) { Navigator.shared.isAlerting = $1 }
            .alert(message == LibraryStore.nothingNew ? "Nothing to add" : "Something went wrong", isPresented: Binding { message != nil } set: { if $0 == false { message = nil } }) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
    }
}

private struct DropHint: View {
    var body: some View {
        Text("Drop a bank file or screenshot to read it")
            .font(Theme.Typography.pageTitle)
            .foregroundStyle(Theme.Colors.onCoral)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.coral.opacity(0.94))
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

private struct ReadingNote: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(spacing: Theme.Spacing.row) {
            ProgressView()
            Text("Reading your screenshot…").font(Theme.Typography.lead).foregroundStyle(Theme.Colors.ink)
            Button("Cancel") { store.stopReadingPictures() }.buttonStyle(.tally)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Colors.ground.opacity(0.94))
        .ignoresSafeArea()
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var columns = NavigationSplitViewVisibility.automatic
    @FocusState private var isSearching: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(isSearching: $isSearching)
                .toolbar { ToolbarItem { AddButton() } }
                .safeAreaBar(edge: .bottom, alignment: .leading) {
                    SettingsLink { Label("Settings", systemImage: "gearshape").contentShape(.rect) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.Colors.inkSoft)
                        .padding(18)
                }
                // The list scrolls under Settings, so it needs a clear edge there.
                .scrollEdgeEffectStyle(.hard, for: .bottom)
                // Its own, or the colour of the page shines through behind the small text.
                .background(Theme.Colors.sidebar, ignoresSafeAreaEdges: .all)
                .navigationSplitViewColumnWidth(min: 264, ideal: 290, max: 380)
        } detail: {
            // Not a navigation stack: picking a row in the sidebar empties it, which would close the page that row opens.
            Group {
                if let plan = navigator.planID.flatMap({ id in store.library.plans.first { $0.id == id } }) {
                    PlanDetailView(plan: plan).id(plan.id)
                } else {
                    ScreenView(screen: navigator.screen)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { RemovedNote() }
        }
        // Out here, so it also works while the sidebar is folded away.
        .background { Button("Find", action: find).keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
    }

    private func find() {
        withAnimation(Theme.Animation.whenAllowed(Theme.Animation.smooth, reduceMotion: reduceMotion)) { columns = .all } completion: { isSearching = true }
    }
}
#else
private struct MainView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Namespace private var opening

    var body: some View {
        // An open subscription belongs to the tab it was opened from.
        TabView(selection: Binding { navigator.screen } set: { navigator.go(to: $0) }) {
            ForEach(Screen.allCases) { screen in
                Tab(screen.title, systemImage: screen.icon, value: screen) {
                    NavigationStack(path: openPlan(on: screen)) {
                        ScreenView(screen: screen)
                            .safeAreaInset(edge: .bottom, spacing: 0) { RemovedNote() }
                            .navigationDestination(for: UUID.self) { PlanPage(id: $0, openedFrom: navigator.openedFrom, opening: opening).id($0).tint(Theme.Colors.coralText) }
                            .tint(Theme.Colors.coralText)
                    }
                    // The bar's buttons sit on coral or on a service's colour, where coral wouldn't show.
                    .tint(Theme.Colors.ink)
                }
            }
        }
        .environment(\.opening, opening)
    }

    /// The subscription open over a screen, if any. Only the visible screen has one, and it closes when the subscription leaves the list.
    private func openPlan(on screen: Screen) -> Binding<[UUID]> {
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
    let opening: Namespace.ID
    /// Kept for as long as the page is there. Going back already forgets it elsewhere.
    @State private var openedFrom: String?
    @Environment(LibraryStore.self) private var store

    init(id: UUID, openedFrom: String?, opening: Namespace.ID) {
        (self.id, self.opening) = (id, opening)
        _openedFrom = State(initialValue: openedFrom)
    }

    var body: some View {
        if let openedFrom { page.navigationTransition(.zoom(sourceID: openedFrom, in: opening)) } else { page }
    }

    @ViewBuilder private var page: some View {
        if let plan = store.library.plans.first(where: { $0.id == id }) { PlanDetailView(plan: plan).id(id) }
    }
}
#endif

private struct ScreenView: View {
    let screen: Screen
    @Environment(LibraryStore.self) private var store

    var body: some View {
        Group {
            switch screen {
            case .home: HomeView()
            case .calendar: CalendarScreen()
            case .settings: SettingsScreen()
            }
        }
        .navigationTitle(screen.title)
        #if os(macOS)
        .toolbar {
            ToolbarSpacer(.flexible)
            if store.isUpdating { ToolbarItem { ProgressView().controlSize(.small).help("Checking for new charges…").accessibilityLabel("Checking for new charges") } }
        }
        #else
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            if screen != .settings { ToolbarItem(placement: .primaryAction) { AddButton().tint(Theme.Colors.ink) } }
        }
        #endif
    }
}

struct AddButton: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button("Add a subscription", systemImage: "plus") { navigator.sheet = .newPlan() }.help("Add a subscription")
    }
}
