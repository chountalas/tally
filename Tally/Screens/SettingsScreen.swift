import SwiftUI
import TallyLibrary
import TallySources
import UniformTypeIdentifiers

enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: String { rawValue.capitalized }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var height
    #endif
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var isErasing = false
    @State private var isDenied = false
    @State private var exporting: ExportFile?
    /// Its own, because on a Mac this is another window.
    @State private var sheet: Sheet?
    @State private var isPickingFile = false
    @State private var isPickingPicture = false

    var body: some View {
        Group {
            #if os(macOS)
            Form { sections }.formStyle(.grouped).grouped()
            #else
            FormPage {
                Headline("Settings", size: Theme.Typography.headline * 0.68).accessibilityAddTraits(.isHeader)
                    // Held sideways there is no status bar over it.
                    .padding(.top, height == .compact ? 12 : 0)
            } content: {
                sections
            }
            // Its first section has a title, which needs more room under the sheet's edge than a row does.
            .contentMargins(.top, 20, for: .scrollContent)
            // Nothing would be in it.
            .toolbarVisibility(.hidden, for: .navigationBar)
            #endif
        }
        .fileExporter(isPresented: Binding { exporting != nil } set: { if $0 == false { exporting = nil } }, document: exporting, contentType: exporting?.type ?? .plainText, defaultFilename: exporting?.name) { result in
            if case let .failure(error) = result { store.message = error.localizedDescription }
        }
        .sheet(item: $sheet) { SheetContent(sheet: $0) }
        // Apart from the exporter: a view opens only one kind of file window.
        .background {
            Color.clear.fileImporter(isPresented: $isPickingFile, allowedContentTypes: StatementFile.types, allowsMultipleSelection: true) { result in
                guard case let .success(urls) = result else { return }
                navigator.go(to: .home)
                Task { await store.openStatements(urls) }
            }
        }
        .screenshotPicker(isPresented: $isPickingPicture)
        .task { isDenied = await Reminders.isDenied() }
        // Asked again on the way back from the system's own settings.
        .onReturn { Task { isDenied = await Reminders.isDenied() } }
    }

    @ViewBuilder private var sections: some View {
        SourcesSection(sheet: $sheet, isPickingFile: $isPickingFile, isPickingPicture: $isPickingPicture)
        reminders
        Section {
            Picker("Appearance", selection: $appearance) { ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) } }
        }
        .listRowBackground(Theme.Colors.row)
        ClaudeSettings()
        Section {
            Menu {
                Button("Renewals as a calendar") { exporting = ExportFile(name: "Subscriptions.ics", type: .calendarEvent, text: store.library.calendarFile(on: store.today)) }
                Button("List as a spreadsheet") { exporting = ExportFile(name: "Subscriptions.csv", type: .commaSeparatedText, text: store.library.spreadsheet(on: store.today)) }
            } label: {
                Text("Export…").fillsRow()
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .foregroundStyle(Theme.Colors.coralText)
            .onRowEdge()
            if store.isSample {
                Button("Leave the sample") { store.leaveSample() }.foregroundStyle(Theme.Colors.coralText)
            } else {
                Button("Erase everything…", role: .destructive) { isErasing = true }
                    .foregroundStyle(Theme.Colors.destructive)
                    .confirmationDialog("Erase everything?", isPresented: $isErasing, titleVisibility: .visible) {
                        Button("Erase everything", role: .destructive) { Task { await store.eraseEverything() } }
                    } message: {
                        Text("Your list, your answers and every connected source. This can’t be undone.")
                    }
            }
        } footer: {
            note("Your list stays on this device. No account, no server, no tracking. Passwords are kept in your keychain.")
        }
        .rowButton()
        .listRowBackground(Theme.Colors.row)
    }

    private var reminders: some View {
        Section {
            Picker("Remind me", selection: setting(\.reminderDays)) {
                ForEach([nil, 0, 1, 2, 3, 7], id: \.self) { Text(Reminders.title($0)).tag($0) }
            }
            Toggle("Bills too", isOn: setting(\.remindsAboutBills)).disabled(store.library.settings.reminderDays == nil)
            if isDenied, let url = Reminders.systemSettings {
                Button("Allow notifications…") { openURL(url) }.rowButton().foregroundStyle(Theme.Colors.coralText)
            }
        } header: {
            FormTitle("Reminders")
        } footer: {
            if isDenied { ProblemText(Reminders.deniedText) } else { note(store.library.settings.reminderDays == nil ? "None, unless a subscription has its own." : "Trials always get a day’s warning.") }
        }
        .listRowBackground(Theme.Colors.row)
    }

    private func setting<Value>(_ path: WritableKeyPath<Library.Settings, Value> & Sendable) -> Binding<Value> {
        Binding { store.library.settings[keyPath: path] } set: { value in
            store.change { $0.settings[keyPath: path] = value }
            // Turning reminders off is no reason to ask for permission.
            guard store.library.settings.reminderDays != nil else { return }
            Task {
                isDenied = await Reminders.askPermission() == false
                await store.refreshReminders()
            }
        }
    }
}

/// The small print under a section.
private func note(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(Theme.Colors.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
}

/// An optional second opinion on names nobody has heard of.
private struct ClaudeSettings: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var problem: String?
    @State private var isOpen = false

    var body: some View {
        Section {
            if store.library.settings.asksClaude {
                LabeledContent("Look up unknown names") {
                    HStack(spacing: 10) {
                        if store.isLookingUpNames { ProgressView().controlSize(.small) }
                        Text(store.isLookingUpNames ? "Looking up names…" : store.lookupProblem == nil ? "On" : "Not working").foregroundStyle(Theme.Colors.inkSoft)
                    }
                }
                if let problem = store.lookupProblem { ProblemText(problem) }
                Button("Turn off") { store.stopUsingClaude() }.rowButton().foregroundStyle(Theme.Colors.coralText)
            } else {
                DisclosureGroup("Look up unknown names", isExpanded: $isOpen) {
                    Text("For a business Tally doesn’t know, it can ask Claude with your own key. Only the name is sent, never amounts, dates or emails.")
                        .font(Theme.Typography.detail).foregroundStyle(Theme.Colors.inkSoft).fixedSize(horizontal: false, vertical: true)
                    SecureField("Claude API key", text: $key, prompt: Text("Paste a key")).onSubmit(turnOn)
                    if let problem { ProblemText(problem) }
                    HStack {
                        Button("Turn on", action: turnOn).disabled(key.isEmpty)
                        Spacer()
                        if let url = ClaudeLookup.keyPageURL { Button("Get a key…") { openURL(url) } }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.Colors.coralText)
                }
            }
        }
        .listRowBackground(Theme.Colors.row)
    }

    private func turnOn() {
        guard key.isEmpty == false else { return }
        do {
            try store.useClaude(key: key)
            (key, problem) = ("", nil)
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.calendarEvent, .commaSeparatedText]
    let name: String
    let type: UTType
    let text: String

    init(name: String, type: UTType, text: String) {
        (self.name, self.type, self.text) = (name, type, text)
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
