import Foundation
import TallySources
import UniformTypeIdentifiers

/// Opens a bank export the person picked or dropped in.
enum StatementFile {
    static let types: [UTType] = [.pdf, .commaSeparatedText, .tabSeparatedText, .plainText]
        + ["ofx", "qfx", "qbo", "xls", "xlsx"].compactMap { UTType(filenameExtension: $0) }

    @concurrent
    static func read(_ url: URL) async throws -> Statement {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        // Checked before opening, since a huge file could fill the memory.
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= StatementReader.mostBytes else { throw StatementReader.Failure.tooLarge }
        let data = try Data(contentsOf: url)
        if data.starts(with: Data("%PDF".utf8)) { return try await StatementReader.readPDF(data) }
        // The first bytes of an Excel file from before 2007.
        guard data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) else { return try StatementReader.read(data) }
        return try url.withUnsafeFileSystemRepresentation { path in
            guard let path, let text = TallyCreateCSVFromXLSFile(path, nil) else { throw StatementReader.Failure.unreadable }
            defer { TallyFreeCString(text) }
            return try StatementReader.read(Data(String(cString: text).utf8))
        }
    }
}
