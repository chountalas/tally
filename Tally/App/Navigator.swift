import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case home, plans, calendar, sources, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .plans: "Subscriptions"
        case .calendar: "Calendar"
        case .sources: "Sources"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .plans: "creditcard"
        case .calendar: "calendar"
        case .sources: "tray.and.arrow.down"
        case .settings: "gearshape"
        }
    }

    /// Settings sits apart from these, behind the gear.
    static let main: [Screen] = [.home, .plans, .calendar, .sources]
}

enum Sheet: Identifiable, Equatable {
    case newPlan
    case editPlan(UUID)
    /// Holds the address when reconnecting a mailbox.
    case mail(String?)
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
    var sheet: Sheet?
    var isPickingFile = false

    func go(to screen: Screen) {
        planID = nil
        self.screen = screen
    }
}
