#if os(macOS)
import AppKit
import TallySources

/// The folder where Apple Mail keeps its emails. A Mac app may read it only after
/// the person picks it, and a bookmark keeps that permission for later.
struct AppleMailFolder {
    let url: URL

    /// Opens the window that asks for it, already at the right folder, so one press is enough.
    @MainActor
    static func ask() {
        let panel = NSOpenPanel()
        panel.directoryURL = home?.appending(path: "Library/Mail", directoryHint: .isDirectory)
        (panel.canChooseFiles, panel.canChooseDirectories) = (false, true)
        panel.message = "This is where Apple Mail keeps your email. Tally looks here for receipts and never changes anything."
        panel.prompt = "Use Apple Mail"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Navigator.shared.go(to: .home)
        Task { await LibraryStore.shared.connectAppleMail(folder) }
    }

    /// Mail loads new email only while it is open.
    static func openMail() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The real one. Inside the sandbox, the usual ways give the app's own container.
    private static var home: URL? {
        getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { URL(filePath: String(cString: $0), directoryHint: .isDirectory) }
    }

    static func bookmark(for folder: URL) throws -> String {
        try folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]).base64EncodedString()
    }

    /// Call `close` when done reading.
    init(bookmark: String) throws {
        var isStale = false
        guard let data = Data(base64Encoded: bookmark), let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &isStale),
              url.startAccessingSecurityScopedResource() else { throw AppleMail.Failure.noAccess }
        self.url = url
    }

    func close() {
        url.stopAccessingSecurityScopedResource()
    }
}
#endif
