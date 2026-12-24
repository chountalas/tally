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
    @Environment(\.openURL) private var openURL
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var isErasing = false
    @State private var isDenied = false
    @State private var exporting: ExportFile?

    var body: some View {
        Page(title: "Settings") {
            reminders
            Section("Appearance") {
                Row("Theme") {
                    Picker("Theme", selection: $appearance) { ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).fixedSize()
                }
            }
            ClaudeSettings()
            Section("Take it with you") {
                Row("Calendar", detail: "Every renewal as a repeating event, for any calendar app") {
                    TallyActionButton(title: "Export") { exporting = ExportFile(name: "Subscriptions.ics", type: .calendarEvent, text: store.library.calendarFile(on: store.today)) }
                }
                RowDivider()
                Row("Spreadsheet", detail: "Your whole list as CSV") {
                    TallyActionButton(title: "Export") { exporting = ExportFile(name: "Subscriptions.csv", type: .commaSeparatedText, text: store.library.spreadsheet(on: store.today)) }
                }
            }
            Section("Privacy") {
                Row("Your list stays on this device", detail: "No account, no server, no tracking. Passwords are kept in your keychain.") { EmptyView() }
                RowDivider()
                Row(store.isSample ? "Leave the sample" : "Erase everything", detail: store.isSample ? "Go back and add your own" : "Your list, your answers and every connected source") {
                    if store.isSample {
                        TallyActionButton(title: "Leave") { store.leaveSample() }
                    } else {
                        TallyActionButton(title: "Erase…", kind: .danger) { isErasing = true }
                            .confirmationDialog("Erase everything?", isPresented: $isErasing, titleVisibility: .visible) {
                                Button("Erase everything", role: .destructive) { Task { await store.eraseEverything() } }
                            } message: {
                                Text("This can’t be undone.")
                            }
                    }
                }
            }
        }
        .fileExporter(isPresented: Binding { exporting != nil } set: { if $0 == false { exporting = nil } }, document: exporting, contentType: exporting?.type ?? .plainText, defaultFilename: exporting?.name) { result in
            if case let .failure(error) = result { store.message = error.localizedDescription }
        }
        .task { await checkPermission() }
        // Asked again on the way back from the system's own settings.
        .onReturn { Task { await checkPermission() } }
    }

    private func checkPermission() async {
        let wasDenied = isDenied
        isDenied = await Reminders.isDenied()
        if wasDenied, isDenied == false { await store.refreshReminders() }
    }

    private var reminders: some View {
        Section("Reminders") {
            Row("Before a charge", detail: reminderDetail) {
                Picker("Before a charge", selection: setting(\.reminderDays)) {
                    Text("Off").tag(Int?.none)
                    Text("On the day").tag(Int?.some(0))
                    ForEach([1, 2, 3, 7], id: \.self) { Text($0 == 1 ? "1 day before" : "\($0) days before").tag(Int?.some($0)) }
                }
                .fixedSize()
            }
            if isDenied, let url = Reminders.systemSettings {
                LinkButton(title: "Turn them on", systemImage: "arrow.up.right") { openURL(url) }.padding([.horizontal, .bottom], 18)
            }
            RowDivider()
            Row("Regular bills too", detail: "Rent, power, phone and the like") {
                Toggle("Regular bills too", isOn: setting(\.remindsAboutBills)).toggleStyle(.switch).disabled(store.library.settings.reminderDays == nil)
            }
        }
    }

    private var reminderDetail: String {
        if isDenied { return Reminders.deniedText }
        return store.library.settings.reminderDays == nil ? "None, unless a subscription has its own" : "Trials always get a day’s warning"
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

/// An optional second opinion on names nobody has heard of.
private struct ClaudeSettings: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var problem: String?

    var body: some View {
        Section("Names Tally doesn’t know") {
            Row("Ask Claude", detail: "Tally knows hundreds of services by heart. For the rest it can ask Claude, with your own API key. Only business names are sent, never amounts, dates or emails.") {
                if store.library.settings.asksClaude { TallyActionButton(title: "Turn off") { store.stopUsingClaude() } }
            }
            if store.library.settings.asksClaude {
                HStack(spacing: 8) {
                    if let problem = store.lookupProblem {
                        ProblemText(problem)
                    } else if store.isLookingUpNames {
                        ProgressView().controlSize(.small)
                        Text("Looking up names…").explanation()
                    } else {
                        Label("On", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.Colors.positive)
                    }
                }
                .padding([.horizontal, .bottom], 18)
            } else {
                HStack(spacing: 10) {
                    SecureField("API key", text: $key, prompt: Text("Paste an API key")).fieldStyle().onSubmit(turnOn)
                    TallyActionButton(title: "Turn on", action: turnOn).disabled(key.isEmpty).opacity(key.isEmpty ? 0.5 : 1)
                }
                .padding(.horizontal, 18)
                if let url = ClaudeLookup.keyPageURL {
                    LinkButton(title: "Get a key", systemImage: "arrow.up.right") { openURL(url) }.padding(.horizontal, 18).padding(.vertical, 14)
                }
                if let problem { ProblemText(problem).padding([.horizontal, .bottom], 18) }
            }
        }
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

private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupLabel(title)
            VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading).listCard()
        }
    }
}

private struct Row<Control: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        (self.title, self.detail) = (title, detail)
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.Colors.textPrimary)
                if let detail { Text(detail).explanation() }
            }
            Spacer(minLength: 8)
            control.labelsHidden()
        }
        .padding(18)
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
