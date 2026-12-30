import AuthenticationServices
import SwiftUI
import TallySources

/// Connects a mailbox. Gmail can be signed in to on Google's own page. The others want
/// an app password for this, so the sheet walks through getting one.
struct ConnectMailSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var address: String
    @State private var password = ""
    @State private var server: String
    @State private var picked: MailProvider?
    @State private var problem: String?
    @State private var isWorking = false
    @State private var work: Task<Void, Never>?

    init(address: String, host: String?) {
        _address = State(initialValue: address)
        let known = MailProvider.all.first { $0.host == host }
        _picked = State(initialValue: known)
        _server = State(initialValue: known == nil ? host ?? "" : "")
    }

    /// Work addresses often live at one of these too, so it can be picked by hand.
    private var provider: MailProvider? {
        // The address wins: once it is recognised, the picker is gone.
        if let known = MailProvider.matching(address) ?? picked { return known }
        let host = server.trimmingCharacters(in: .whitespaces)
        return host.isEmpty ? nil : .other(host: host)
    }

    private var isAddress: Bool { address.wholeMatch(of: /\s*[^@\s]+@[^@\s]+\.[^@\s]+\s*/) != nil }

    private var isReady: Bool { isAddress && password.isEmpty == false && provider != nil }

    var body: some View {
        SheetFrame(title: "Connect your email", action: "Connect", isReady: isReady, isWorking: isWorking, perform: connect) {
            if let clientID = LibraryStore.googleClientID {
                Section {
                    Button("Sign in with Google…") { signIn(clientID) }.rowButton().foregroundStyle(Theme.Colors.coralText).disabled(isWorking)
                } header: {
                    FormTitle("Gmail")
                } footer: {
                    Text("Tally reads the emails that look like billing, and can’t send, change or delete any. Google hasn’t checked Tally yet and says so: press Advanced, then Go to Tally.")
                        .font(.footnote).foregroundStyle(Theme.Colors.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
                }
                .listRowBackground(Theme.Colors.row)
            }
            Section {
                TextField("Email address", text: $address, prompt: Text(verbatim: "you@gmail.com")).textContentType(.emailAddress).autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.emailAddress)
                #endif
                if isAddress, MailProvider.matching(address) == nil {
                    Picker("Mail service", selection: $picked) {
                        Text("Other").tag(MailProvider?.none)
                        ForEach(MailProvider.all) { Text($0.name).tag(MailProvider?.some($0)) }
                    }
                    if picked == nil {
                        LabeledContent("Mail server (IMAP)") {
                            TextField("Mail server (IMAP)", text: $server, prompt: Text(verbatim: "imap.example.com")).labelsHidden().multilineTextAlignment(.trailing).autocorrectionDisabled()
                            #if os(iOS)
                                .textInputAutocapitalization(.never).keyboardType(.URL)
                            #endif
                        }
                    }
                }
            } header: {
                if LibraryStore.googleClientID != nil { FormTitle("Any mailbox, with an app password") }
            } footer: {
                Text("Tally opens only emails that look like billing. It keeps the price, date and subject line, never the email.")
                    .font(.footnote).foregroundStyle(Theme.Colors.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
            }
            .listRowBackground(Theme.Colors.row)
            if let provider {
                if let url = provider.appPasswordURL {
                    Section { Steps(steps: steps(for: provider), link: "Open \(provider.name)’s page…", url: url) } header: { FormTitle("\(provider.name) needs an app password") }
                        .listRowBackground(Theme.Colors.row)
                }
                Section {
                    SecureField(provider.appPasswordURL == nil ? "Password" : "App password", text: $password, prompt: Text(provider.appPasswordURL == nil ? "Password" : "Paste it here"))
                }
                .listRowBackground(Theme.Colors.row)
            }
            if let problem { ProblemText(problem).listRowBackground(Theme.Colors.row) }
        }
        // Cancel means nothing is connected, even if the server answers later.
        .onDisappear { work?.cancel() }
    }

    private func connect() {
        guard isReady, let provider else { return }
        perform { try await store.connectMail(provider, address: address, password: password) }
    }

    private func signIn(_ clientID: String) {
        let google = GoogleSignIn(clientID: clientID)
        guard let page = google.page else { return }
        perform {
            await store.finishSigningOut()
            let callback = try await webAuthentication.authenticate(using: page, callback: .customScheme(google.callbackScheme), additionalHeaderFields: [:])
            try await store.connectGoogle(google, callback: callback)
        }
    }

    private func perform(_ connecting: @escaping () async throws -> Void) {
        guard isWorking == false else { return }
        (isWorking, problem) = (true, nil)
        work = Task {
            do {
                try await connecting()
                navigator.go(to: .home)
                dismiss()
            } catch ASWebAuthenticationSessionError.canceledLogin {
                // Closing the page is an answer too.
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func steps(for provider: MailProvider) -> [String] {
        switch provider.id {
        case "gmail": ["Open the page below and sign in. It needs 2-Step Verification to be on.", "Type “Tally” as the name and press Create.", "Copy the 16 letters and paste them here."]
        case "icloud": ["Open the page below and sign in.", "Choose App-Specific Passwords and add one called “Tally”.", "Copy it and paste it here."]
        case "fastmail": ["Open the page below and choose New app password.", "Give it read-only mail (IMAP) access.", "Copy it and paste it here."]
        default: ["Open the page below and sign in.", "Choose to generate an app password and call it “Tally”.", "Copy it and paste it here."]
        }
    }
}

/// Connects bank accounts through SimpleFIN, which hands over a one-time token.
struct ConnectBankSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var problem: String?
    @State private var isWorking = false
    @State private var work: Task<Void, Never>?

    private var isReady: Bool { token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }

    var body: some View {
        SheetFrame(title: "Connect your bank", action: "Connect", isReady: isReady, isWorking: isWorking, perform: connect) {
            Section {
                Steps(steps: ["Open SimpleFIN, make an account and add your bank and cards.", "Under Apps, make a new connection for Tally.", "Copy the setup token and paste it here. It works once."],
                      link: "Open SimpleFIN…", url: SimpleFINClient.signUpURL)
            } footer: {
                Text("SimpleFIN is a separate service that signs in to your bank, about $1.50 a month. It can read your transactions but not move money, and Tally never sees your bank password.")
                    .font(.footnote).foregroundStyle(Theme.Colors.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
            }
            .listRowBackground(Theme.Colors.row)
            Section { TextField("Setup token", text: $token, prompt: Text("Paste it here"), axis: .vertical).lineLimit(1...3).autocorrectionDisabled() }
                .listRowBackground(Theme.Colors.row)
            if let problem { ProblemText(problem).listRowBackground(Theme.Colors.row) }
        }
        // Cancel means nothing is connected, even if the server answers later.
        .onDisappear { work?.cancel() }
    }

    private func connect() {
        guard isReady, isWorking == false else { return }
        (isWorking, problem) = (true, nil)
        work = Task {
            do {
                try await store.connectBank(setupToken: token)
                navigator.go(to: .home)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}
