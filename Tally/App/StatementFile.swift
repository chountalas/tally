import Foundation
import TallySources
import UniformTypeIdentifiers

/// Opens a bank export the person picked or dropped in.
enum StatementFile {
    static let types: [UTType] = [.image, .commaSeparatedText, .tabSeparatedText, .plainText]
        + ["ofx", "qfx", "qbo", "xls", "xlsx"].compactMap { UTType(filenameExtension: $0) }

    static func isPicture(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    /// Looks for subscriptions in a screenshot.
    @concurrent
    static func readPicture(_ url: URL) async throws -> [SeenSubscription] {
        try await ScreenshotReader.read(try data(of: url))
    }

    private static func data(of url: URL) throws -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        // Checked before opening, since a huge file could fill the memory.
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= StatementReader.mostBytes else { throw StatementReader.Failure.tooLarge }
        return try Data(contentsOf: url)
    }

    @concurrent
    static func read(_ url: URL) async throws -> Statement {
        let data = try data(of: url)
        // The first bytes of an Excel file from before 2007.
        guard data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) else { return try StatementReader.read(data) }
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try url.withUnsafeFileSystemRepresentation { path in
            guard let path, let text = TallyCreateCSVFromXLSFile(path, nil) else { throw StatementReader.Failure.unreadable }
            defer { TallyFreeCString(text) }
            return try StatementReader.read(Data(String(cString: text).utf8))
        }
    }
}
