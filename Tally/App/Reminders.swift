import SwiftUI
import TallyCore
import TallyLibrary
import UserNotifications

/// Notifications before a charge. The whole set is replaced after every change,
/// so a cancelled or edited plan never leaves an old reminder behind.
enum Reminders {
    /// The system keeps 64 at most.
    private static let most = 60

    static func title(_ days: Int?) -> String {
        switch days {
        case nil: "Never"
        case 0: "On the day"
        case 1: "1 day before"
        case let days?: "\(days) days before"
        }
    }

    static func isUndecided() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
    }

    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Allowed and due, but none are set: notifications were off until now.
    static func areMissing(for library: Library, today: Day) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard planned(for: library, today: today).isEmpty == false, await center.notificationSettings().authorizationStatus == .authorized else { return false }
        return await center.pendingNotificationRequests().isEmpty
    }

    static var deniedText: String {
        #if os(macOS)
        "Notifications for Tally are turned off in System Settings"
        #else
        "Notifications for Tally are turned off in the Settings app"
        #endif
    }

    /// Where notifications can be turned back on.
    @MainActor static var systemSettings: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")
        #else
        URL(string: UIApplication.openNotificationSettingsURLString)
        #endif
    }

    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Takes back every reminder, the ones already on screen included.
    static func clear() async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    static func refresh(for library: Library, today: Day) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        for (due, days, date) in planned(for: library, today: today) {
            let time = Calendar.current.dateComponents([.year, .month, .day, .hour], from: date)
            try? await center.add(UNNotificationRequest(
                identifier: due.id, content: content(for: due, days: days, today: today),
                trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false)
            ))
        }
    }

    private static func planned(for library: Library, today: Day) -> [(due: Library.Due, days: Int, date: Date)] {
        // More than a year, so a yearly renewal is covered even if nobody opens
        // the app in the weeks before it.
        let planned = library.due(from: today, through: today.adding(days: 400), today: today).compactMap { due -> (due: Library.Due, days: Int, date: Date)? in
            guard var days = lead(for: due, settings: library.settings) else { return nil }
            // Found too late for its usual day, like a week's trial with a
            // week's notice: say so the morning after instead.
            if due.day.adding(days: -days) <= due.plan.added { days = due.day - due.plan.added - 1 }
            let day = due.day.adding(days: -days).components
            let date = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 9))
            guard days >= 0, let date, date > .now else { return nil }
            return (due, days, date)
        }.sorted { $0.date < $1.date }
        // Every plan's next one goes first, or a dozen monthly plans would crowd
        // out the yearly renewal people forget.
        var reminded: Set<UUID> = []
        let next = planned.filter { reminded.insert($0.due.plan.id).inserted }
        let first = Set(next.map(\.due.id))
        let later = planned.filter { first.contains($0.due.id) == false }
        return Array((next + later).prefix(most))
    }

    /// How many days ahead to say something, or `nil` for no reminder.
    private static func lead(for due: Library.Due, settings: Library.Settings) -> Int? {
        let plan = due.plan
        if let own = plan.edits.reminderDays { return own < 0 ? nil : own }
        return usual(isTrial: isTrialEnd(due), isBill: plan.isBill, cadence: plan.cadence, settings: settings)
    }

    /// The same for a plan without a setting of its own.
    static func usual(isTrial: Bool, isBill: Bool, cadence: Cadence, settings: Library.Settings) -> Int? {
        guard let days = settings.reminderDays else { return nil }
        // A trial is the one charge that is still easy to avoid.
        if isTrial { return max(days, 1) }
        if isBill, settings.remindsAboutBills == false { return nil }
        return cadence == .weekly || cadence == .biweekly ? nil : days
    }

    /// A trial ends once. The charges after it are ordinary renewals.
    private static func isTrialEnd(_ due: Library.Due) -> Bool {
        due.plan.status(on: due.day) == .trial
    }

    private static func content(for due: Library.Due, days: Int, today: Day) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        let when = days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"
        let isTrial = isTrialEnd(due)
        content.title = isTrial ? "Your \(due.plan.name) trial ends \(when)" : "\(due.plan.name) renews \(when)"
        let price = due.plan.amount.map { $0.formatted(.currency(code: due.plan.currency)) }
        content.body = isTrial
            ? "Cancel before then if you don’t want to pay\(price.map { " \($0)" } ?? "")."
            : "\(price ?? "The next charge") on \(due.day.label(relativeTo: today))."
        content.sound = .default
        content.userInfo = ["plan": due.plan.id.uuidString]
        return content
    }
}
