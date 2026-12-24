import Foundation
import TallyCore
import TallySources
import Testing

/// Old Excel files are read by a C library that isn't part of the package, so
/// the tests in `Core` can't reach it.
struct ExcelFileTests {
    private static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")

    @Test(arguments: [
        ("SampleImport.xlsx", [Day(2025, 1, 1), Day(2025, 2, 1), Day(2025, 3, 1)]),
        ("SampleImport.xls", [Day(2025, 1, 4), Day(2025, 2, 4), Day(2025, 3, 18)])
    ])
    func readsNewAndOldExcelFiles(name: String, days: [Day]) async throws {
        let charges = try await StatementFile.read(Self.fixtures.appending(path: name)).charges.sorted { $0.day < $1.day }
        #expect(charges.map(\.descriptor) == ["Netflix", "Netflix", "Spotify"])
        #expect(charges.map(\.day) == days)
        #expect(charges.map(\.amount) == ["15.49", "15.49", "10.99"].compactMap { Decimal(string: $0) })
    }

    @Test(arguments: ["SampleImport.xlsx", "SampleImport.xls"])
    func aDamagedFileIsAnErrorNotACrash(name: String) async throws {
        let whole = try Data(contentsOf: Self.fixtures.appending(path: name))
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(name)")
        defer { try? FileManager.default.removeItem(at: file) }
        try whole.prefix(whole.count / 2).write(to: file)
        await #expect(throws: (any Error).self) { try await StatementFile.read(file) }
    }
}
