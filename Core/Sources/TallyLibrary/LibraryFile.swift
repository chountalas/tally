import Foundation

/// Reads and writes the library. Every save goes to a new file that then takes
/// the old one's place, and the previous version is kept beside it.
public struct LibraryFile: Sendable {
    public enum Failure: LocalizedError {
        case fromNewerVersion

        public var errorDescription: String? {
            "This library was saved by a newer version of Tally. Update Tally to open it."
        }
    }

    public let url: URL
    private var backup: URL { url.deletingPathExtension().appendingPathExtension("previous.json") }
    private var damaged: URL { url.deletingPathExtension().appendingPathExtension("damaged.json") }

    public init(url: URL) {
        self.url = url
    }

    /// `Application Support/Tally/library.json`, inside the app's own container.
    public static func standard() throws -> LibraryFile {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appending(path: "Tally")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return LibraryFile(url: folder.appending(path: "library.json"))
    }

    /// `nil` when nothing has been saved yet. Falls back to the previous version
    /// if the latest can't be read, and sets the unreadable file aside.
    public func load() throws -> (library: Library, isFromBackup: Bool)? {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) || files.fileExists(atPath: backup.path) else { return nil }
        do {
            return (try decode(url), false)
        } catch let failure as Failure {
            throw failure
        } catch {
            let library = try decode(backup)
            try? files.removeItem(at: damaged)
            try? files.moveItem(at: url, to: damaged)
            return (library, true)
        }
    }

    private func decode(_ file: URL) throws -> Library {
        struct Header: Decodable { let version: Int }
        let data = try Data(contentsOf: file)
        guard try JSONDecoder().decode(Header.self, from: data).version <= Library.currentVersion else { throw Failure.fromNewerVersion }
        return try JSONDecoder().decode(Library.self, from: data)
    }

    public func save(_ library: Library) throws {
        var library = library
        library.version = library.sources.contains { $0.kind == .appleMail } ? 2 : 1
        let data = try JSONEncoder().encode(library)
        let files = FileManager.default
        if files.fileExists(atPath: url.path) {
            try? files.removeItem(at: backup)
            try? files.copyItem(at: url, to: backup)
        }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Erases the library, its previous version and any damaged copy set aside.
    public func erase() throws {
        for file in [url, backup, damaged] where FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }
}
