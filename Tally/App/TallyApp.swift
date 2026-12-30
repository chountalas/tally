import SwiftUI
import UserNotifications

@main
struct TallyApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    #else
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    #endif
    @AppStorage("appearance") private var appearance = Appearance.system
    private let store = LibraryStore.shared
    private let navigator = Navigator.shared

    var body: some Scene {
        #if os(macOS)
        Window("Tally", id: "main") { root.frame(minWidth: 860, minHeight: 600) }
            .defaultSize(width: 1080, height: 780)
            .commands { TallyCommands(store: store, navigator: navigator) }
        Settings { SettingsWindow().environment(store).environment(navigator).preferredColorScheme(appearance.scheme) }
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
            .onReturn { store.refreshDay() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.refreshDay() }
            .onOpenURL { url in
                if url.isFileURL { Task { await store.openStatements([url]) } }
            }
    }

    private func start() async {
        #if DEBUG
        // `-sample YES -screen calendar` opens one screen with invented data,
        // and `-plan Netflix` one subscription.
        let options = UserDefaults.standard
        if options.bool(forKey: "sample") {
            await store.open()
            store.showSample()
            if let screen = options.string(forKey: "screen").flatMap(Screen.init) { navigator.go(to: screen) }
            navigator.planID = options.string(forKey: "plan").flatMap { name in store.library.plans.first { $0.name == name }?.id }
            return
        }
        #endif
        await store.open()
    }
}

#if os(macOS)
/// Settings belong to the list, so there are none until it is open.
private struct SettingsWindow: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.appearsActive) private var isActive
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if store.phase == .ready {
                SettingsScreen().frame(width: 480, height: 620)
            } else {
                Text("Open your list first.").foregroundStyle(Theme.Colors.inkSoft).frame(width: 480, height: 200)
            }
        }
        .tallyType()
        .modifier(ProblemAlert(isInSettings: true))
        .onChange(of: isActive, initial: true) { Navigator.shared.isUsingSettings = isActive }
        .onDisappear { Navigator.shared.isUsingSettings = false }
        // What a screenshot has in it shows in the main window.
        .onChange(of: store.pictureReadings.isEmpty) { _, isDone in if isDone == false { openWindow(id: "main") } }
    }
}

private struct TallyCommands: Commands {
    let store: LibraryStore
    let navigator: Navigator

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Group {
                Button("New Subscription…") { navigator.sheet = .newPlan() }.keyboardShortcut("n")
                Button("Pick Subscriptions…") { navigator.sheet = .picker }
                Divider()
                Button("Use Apple Mail…") { AppleMailFolder.ask() }
                Button("Connect Email…") { navigator.sheet = .mail }
                Button("Connect Bank…") { navigator.sheet = .bank }
                Button("Open Bank File…") { navigator.isPickingFile = true }.keyboardShortcut("o")
                Button("Read Screenshot…") { navigator.isPickingPicture = true }
            }
            .disabled(store.phase != .ready)
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(Screen.main.enumerated()), id: \.element) { index, screen in
                Button(screen.title) { navigator.go(to: screen) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            .disabled(store.library.isEmpty)
            Divider()
            Button("Check for New Charges") { store.update() }.keyboardShortcut("r").disabled(store.isUpdating)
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
        Theme.Typography.applyToBars()
        return true
    }
}
#endif

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Tapping a reminder opens the subscription it is about. The system must
    /// get its answer on the main thread, or it stops the app. The async form
    /// of this method answers from another one.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = (response.notification.request.content.userInfo["plan"] as? String).flatMap(UUID.init)
        nonisolated(unsafe) let finish = completionHandler
        Task { @MainActor in
            if let id { Navigator.shared.planID = id }
            finish()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
