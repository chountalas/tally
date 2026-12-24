import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case home, calendar, sources, settings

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
        case .sources: "Sources"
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
        case .sources: "tray.and.arrow.down"
        case .settings: "gearshape"
        }
    }

    /// Settings sits apart from these, behind the gear.
    static let main: [Screen] = [.home, .calendar, .sources]
}

enum Sheet: Identifiable, Equatable {
    case newPlan(named: String = "")
    case editPlan(UUID)
    case mail
    case reconnectMail(host: String, address: String)
    case bank

    var id: String { "\(self)" }
}

/// Where the person is in the app.
@MainActor
@Observable
final class Navigator {
    static let shared = Navigator()

    var screen = Screen.home
    var planID: UUID?
    /// The month the calendar shows, counted from this one. Kept while a
    /// subscription is open over it.
    var month = 0
    var sheet: Sheet?
    var isPickingFile = false
    /// The Mac's Settings window is the one in front.
    var isUsingSettings = false

    func go(to screen: Screen) {
        planID = nil
        #if os(macOS)
        // A phone's tab stays where it was left.
        if screen != .calendar { month = 0 }
        #endif
        self.screen = screen
    }
}
