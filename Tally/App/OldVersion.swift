import CoreSpotlight
import Foundation
import UserNotifications

/// What versions before 0.2 left behind. They kept the list in a database this
/// version doesn't read.
enum OldVersion {
    /// Only inside the app's own container. In a shared folder a file with this
    /// name could belong to another app.
    private static var database: URL? {
        #if os(macOS)
        guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil else { return nil }
        #endif
        return URL.applicationSupportDirectory.appending(path: "default.store")
    }

    static var hasList: Bool {
        database.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// Its reminders and search results lead nowhere now, and the language model
    /// it could download is five gigabytes nothing uses. The list itself stays
    /// until the person erases it.
    static func retire() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("renewal.") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: ["tally.subscription", "tally.renewal"])
        if let folder = database?.deletingLastPathComponent(), let app = Bundle.main.bundleIdentifier {
            try? FileManager.default.removeItem(at: folder.appending(path: app).appending(path: "Models"))
        }
    }

    static func eraseList() throws {
        guard let database else { return }
        let folder = database.deletingLastPathComponent()
        for name in ["default.store", "default.store-shm", "default.store-wal", ".default_SUPPORT"] {
            let file = folder.appending(path: name)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
    }
}
