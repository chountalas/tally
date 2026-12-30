import SwiftUI
import TallyLibrary
import TallySources

enum Screen: String, CaseIterable, Identifiable {
    case home, calendar, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        #if os(macOS)
        // The list itself is in the sidebar.
        case .home: "Overview"
        #else
        case .home: "Subscriptions"
        #endif
        case .calendar: "Calendar"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        #if os(macOS)
        case .home: "house"
        #else
        case .home: "creditcard"
        #endif
        case .calendar: "calendar"
        case .settings: "gearshape"
        }
    }

    /// Settings sits apart from these, behind the gear.
    static let main: [Screen] = [.home, .calendar]
}

enum Sheet: Identifiable, Equatable {
    case newPlan(named: String = "")
    case editPlan(UUID)
    case picker
    case seen(SeenPicture, unread: Int)
    case mail
    case reconnectMail(host: String, address: String)
    case bank

    var id: String { "\(self)" }

    /// Signs in again, when that is what a source needs.
    static func reconnect(_ source: Source) -> Sheet? {
        guard source.trouble == .signIn else { return nil }
        return switch source.kind {
        case let .mail(host, address): .reconnectMail(host: host, address: address)
        case .google: .mail
        case .bank: .bank
        // A folder is picked in the system's own window.
        case .appleMail, .file: nil
        }
    }
}

/// Where the person is in the app.
@MainActor
@Observable
final class Navigator {
    static let shared = Navigator()

    var screen = Screen.home
    var planID: UUID? { didSet { openedFrom = nil } }
    /// What was pressed to open the subscription, so its page can grow out of it.
    private(set) var openedFrom: String?
    /// The month the calendar shows, counted from this one. Kept while a
    /// subscription is open over it.
    var month = 0
    var sheet: Sheet? { didSet { if sheet != nil { hasSheet = true } } }
    /// Until it's off the screen. A message or another sheet that comes up before that never shows.
    private(set) var hasSheet = false
    /// What came up while something else was open, so nothing half typed is lost. By its turn there may be nothing left to show.
    private var waiting: [() -> Sheet?] = []
    /// A message is showing.
    var isAlerting = false { didSet { showNext() } }
    var isPickingFile = false
    var isPickingPicture = false
    /// The Mac's Settings window is the one in front.
    var isUsingSettings = false

    func open(_ plan: Plan, from source: String? = nil) {
        planID = plan.id
        openedFrom = source
    }

    func showWhenFree(_ next: @escaping () -> Sheet?) {
        waiting.append(next)
        showNext()
    }

    func showNothingElse() { waiting = [] }

    func sheetClosed() {
        hasSheet = sheet != nil
        showNext()
    }

    private func showNext() {
        while hasSheet == false, isAlerting == false, waiting.isEmpty == false { sheet = waiting.removeFirst()() }
    }

    func go(to screen: Screen) {
        planID = nil
        #if os(macOS)
        // A phone's tab stays where it was left.
        if screen != .calendar { month = 0 }
        #endif
        self.screen = screen
    }
}
