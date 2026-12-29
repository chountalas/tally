import PhotosUI
import SwiftUI
import TallySources

extension View {
    /// Asks for screenshots from the photo library. The system shows it, so Tally only ever sees the ones picked.
    func screenshotPicker(isPresented: Binding<Bool>) -> some View {
        modifier(ScreenshotPicker(isPresented: isPresented))
    }
}

private struct ScreenshotPicker: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(LibraryStore.self) private var store
    @State private var picked: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $picked, maxSelectionCount: 10, matching: .images)
            .onChange(of: picked) { _, items in
                guard items.isEmpty == false else { return }
                picked = []
                Navigator.shared.go(to: .home)
                Task { await store.openPictures(items.map { item in { try await Self.read(item) } }) }
            }
    }

    @concurrent
    private static func read(_ item: PhotosPickerItem) async throws -> [SeenSubscription] {
        guard let data = try await item.loadTransferable(type: Data.self) else { throw ScreenshotReader.Failure.unreadable }
        return try await ScreenshotReader.read(data)
    }
}
