import AppIntents
import Foundation
import TallyCore
import TallyLibrary

/// Both need an unlocked device, so Siri never reads a list out to a stranger.
struct MonthlyCostIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Monthly Subscription Cost"
    static let description = IntentDescription("Adds up what your subscriptions cost in a month.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some ReturnsValue<Double> & ProvidesDialog {
        let overview = try await LibraryStore.shared.overviewForShortcuts()
        let count = overview.subscriptionCount
        let others = overview.otherCurrencies.isEmpty ? "" : " Add \(overview.otherCurrencies.listed) in other currencies."
        return .result(
            value: NSDecimalNumber(decimal: overview.subscriptions).doubleValue,
            dialog: "You pay \(overview.subscriptions.money(overview.currency)) a month for \(count) \(count == 1 ? "subscription" : "subscriptions").\(others)"
        )
    }
}

struct UpcomingChargesIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Upcoming Charges"
    static let description = IntentDescription("Lists the subscriptions and bills due in the next 7 days.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some ReturnsValue<[String]> & ProvidesDialog {
        let overview = try await LibraryStore.shared.overviewForShortcuts()
        let today = LibraryStore.shared.today
        let lines = overview.nextMonth.filter { $0.day - today <= 7 }.map { due in
            [due.plan.name, due.plan.amount?.money(due.plan.currency), due.day.phrase(relativeTo: today)].compactMap(\.self).joined(separator: " ")
        }
        return .result(value: lines, dialog: lines.isEmpty ? "Nothing is due in the next 7 days." : "Coming up: \(lines.formatted(.list(type: .and))).")
    }
}

struct TallyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MonthlyCostIntent(), phrases: ["What do I spend on subscriptions in \(.applicationName)"], shortTitle: "Monthly Cost", systemImageName: "creditcard")
        AppShortcut(intent: UpcomingChargesIntent(), phrases: ["What’s renewing soon in \(.applicationName)"], shortTitle: "Upcoming Charges", systemImageName: "calendar")
    }
}

private extension LibraryStore {
    /// Shortcuts can run before the window has opened the saved list.
    func overviewForShortcuts() async throws -> Overview {
        await open()
        // The app may have been in the background since yesterday.
        refreshDay()
        if case let .failed(reason) = phase { throw ShortcutProblem(errorDescription: reason) }
        guard isSample == false else { throw ShortcutProblem(errorDescription: "Tally is showing sample data. Leave the sample first.") }
        return overview
    }
}

private struct ShortcutProblem: LocalizedError { let errorDescription: String? }
