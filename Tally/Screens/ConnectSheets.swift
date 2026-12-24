import SwiftUI
import TallySources

/// Connects a mailbox. Mail services want an app password for this, so the
/// sheet walks through getting one.
struct ConnectMailSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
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

    var body: some View {
        OldSheetFrame(title: "Connect your email", action: isWorking ? "Checking…" : "Connect", isReady: isAddress && password.isEmpty == false && provider != nil, isWorking: isWorking, perform: connect) {
            Text("Tally opens receipts, renewals and cancellations, and leaves everything else alone. It keeps the price, date and subject line on this device, never the email itself.")
                .explanation()
            Field("Email address") {
                TextField("Email address", text: $address, prompt: Text(verbatim: "you@gmail.com")).fieldStyle().textContentType(.emailAddress).autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.emailAddress)
                #endif
            }
            if isAddress, MailProvider.matching(address) == nil {
                Field("Who runs this mailbox?") {
                    Picker("Who runs this mailbox?", selection: $picked) {
                        Text("Another service").tag(MailProvider?.none)
                        ForEach(MailProvider.all) { Text($0.name).tag(MailProvider?.some($0)) }
                    }
                }
                if picked == nil {
                    Field("Mail server (IMAP)") { TextField("Mail server", text: $server, prompt: Text(verbatim: "imap.example.com")).fieldStyle().autocorrectionDisabled() }
                }
            }
            if let provider {
                OldSteps(provider: provider)
                Field(provider.appPasswordURL == nil ? "Password" : "App password") {
                    SecureField("App password", text: $password, prompt: Text(provider.appPasswordURL == nil ? "" : "Paste it here")).fieldStyle()
                }
            }
            if let problem { ProblemText(problem) }
        }
        // Cancel means nothing is connected, even if the server answers later.
        .onDisappear { work?.cancel() }
    }

    private func connect() {
        guard let provider else { return }
        (isWorking, problem) = (true, nil)
        work = Task {
            do {
                try await store.connectMail(provider, address: address, password: password)
                navigator.go(to: .sources)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}

private struct OldSteps: View {
    let provider: MailProvider
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let url = provider.appPasswordURL {
            VStack(alignment: .leading, spacing: 11) {
                Text("\(provider.name) needs an app password").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.Colors.textPrimary)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)").font(Theme.Typography.rounded(13, .heavy)).foregroundStyle(Theme.Colors.accent).frame(width: 14)
                        Text(step).font(.system(size: 13.5)).foregroundStyle(Theme.Colors.textPrimary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                LinkButton(title: "Open \(provider.name)’s page", systemImage: "arrow.up.right") { openURL(url) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.Colors.accentSoft.opacity(0.6), in: .rect(cornerRadius: Theme.Radius.md, style: .continuous))
        }
    }

    private var steps: [String] {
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
    @Environment(\.openURL) private var openURL
    @State private var token = ""
    @State private var problem: String?
    @State private var isWorking = false
    @State private var work: Task<Void, Never>?

    var body: some View {
        OldSheetFrame(title: "Connect your bank", action: isWorking ? "Checking…" : "Connect", isReady: token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false, isWorking: isWorking, perform: connect) {
            Text("SimpleFIN is a separate service that signs in to your bank and passes on your transactions. It is read-only, so nothing can move money, and Tally never sees your bank password. SimpleFIN charges about $1.50 a month.")
                .explanation()
            VStack(alignment: .leading, spacing: 11) {
                ForEach(Array(["Open SimpleFIN, make an account and add your bank and cards.", "Under Apps, make a new connection for Tally.", "Copy the setup token and paste it here. It works once."].enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)").font(Theme.Typography.rounded(13, .heavy)).foregroundStyle(Theme.Colors.accent).frame(width: 14)
                        Text(step).font(.system(size: 13.5)).foregroundStyle(Theme.Colors.textPrimary)
                    }
                }
                if let url = SimpleFINClient.signUpURL { LinkButton(title: "Open SimpleFIN", systemImage: "arrow.up.right") { openURL(url) } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.Colors.accentSoft.opacity(0.6), in: .rect(cornerRadius: Theme.Radius.md, style: .continuous))
            Field("Setup token") { TextField("Setup token", text: $token, prompt: Text("Paste it here"), axis: .vertical).lineLimit(2...3).fieldStyle().autocorrectionDisabled() }
            if let problem { ProblemText(problem) }
        }
        // Cancel means nothing is connected, even if the server answers later.
        .onDisappear { work?.cancel() }
    }

    private func connect() {
        (isWorking, problem) = (true, nil)
        work = Task {
            do {
                try await store.connectBank(setupToken: token)
                navigator.go(to: .sources)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}
