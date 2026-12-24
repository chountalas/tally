import SwiftUI
import UserNotifications

@main
struct TallyApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    #else
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    #endif
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = Appearance.system
    private let store = LibraryStore.shared
    private let navigator = Navigator.shared

    var body: some Scene {
        #if os(macOS)
        Window("Tally", id: "main") { root.frame(minWidth: 860, minHeight: 600) }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1140, height: 800)
            .commands { TallyCommands(store: store, navigator: navigator) }
        #else
        WindowGroup { root }
        #endif
    }

    private var root: some View {
        AppShell()
            .environment(store)
            .environment(navigator)
            .preferredColorScheme(appearance.scheme)
            .task { await start() }
            .onChange(of: phase) { if phase == .active { store.refreshDay() } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.refreshDay() }
            .onOpenURL { url in
                if url.isFileURL { Task { await store.openStatements([url]) } }
            }
    }

    private func start() async {
        #if DEBUG
        // `-sample YES -screen calendar` opens one screen with invented data.
        let options = UserDefaults.standard
        if options.bool(forKey: "sample") {
            await store.open()
            store.showSample()
            if let screen = options.string(forKey: "screen").flatMap(Screen.init) { navigator.go(to: screen) }
            return
        }
        #endif
        await store.open()
    }
}

#if os(macOS)
private struct TallyCommands: Commands {
    let store: LibraryStore
    let navigator: Navigator

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Group {
                Button("New Subscription…") { navigator.sheet = .newPlan }.keyboardShortcut("n")
                Button("Open Bank File…") { navigator.isPickingFile = true }.keyboardShortcut("o")
            }
            .disabled(store.phase != .ready)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { navigator.go(to: .settings) }.keyboardShortcut(",").disabled(store.library.isEmpty)
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(Screen.main.enumerated()), id: \.element) { index, screen in
                Button(screen.title) { navigator.go(to: screen) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            .disabled(store.library.isEmpty)
            Divider()
            Button("Update Now") { store.update() }.keyboardShortcut("r").disabled(store.isUpdating)
            Divider()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Quitting right after a change must not lose it.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await LibraryStore.shared.finishSaving()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#else
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
}
#endif

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Tapping a reminder opens the subscription it is about.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = (response.notification.request.content.userInfo["plan"] as? String).flatMap(UUID.init) else { return }
        await MainActor.run { Navigator.shared.planID = id }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
