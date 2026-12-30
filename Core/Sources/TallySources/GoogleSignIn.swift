import CryptoKit
import Foundation

/// Signing in on Google's own page, so Tally never sees a password. What comes back
/// is a key that can only read mail, and that the person can take back at any time.
public struct GoogleSignIn: Sendable {
    public enum Failure: LocalizedError, Equatable {
        case notAllowed, signedOut, blocked, busy, unreadable

        public var errorDescription: String? {
            switch self {
            case .notAllowed: "Tally can’t look for receipts without permission to read your email. Sign in again and leave that box ticked."
            case .signedOut: "Google signed Tally out. Sign in again."
            case .blocked: "The company or school behind this address doesn’t let apps read its email."
            case .busy: "Google is busy or has had enough requests for now. Try again later."
            case .unreadable: "Google sent something Tally couldn’t read. Try again later."
            }
        }
    }

    static let scope = "https://www.googleapis.com/auth/gmail.readonly"

    private let clientID: String
    private let state = Self.random()
    /// Proves that whoever trades in the code is who asked for it.
    private let verifier = Self.random()

    /// The client ID names the app. It isn't a secret, and this kind has none.
    public init(clientID: String) {
        self.clientID = clientID
    }

    public var callbackScheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }

    private var redirect: String { "\(callbackScheme):/signed-in" }

    /// The page to open in the browser.
    public var page: URL? {
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        return URL(string: "https://accounts.google.com/o/oauth2/v2/auth?" + Self.form([
            "client_id": clientID, "redirect_uri": redirect, "response_type": "code", "scope": Self.scope, "state": state,
            "code_challenge": challenge, "code_challenge_method": "S256", "prompt": "select_account consent"
        ]))
    }

    /// What the person gave Tally. Whoever has it either keeps the key or signs out,
    /// or Google would go on accepting a key that nobody has.
    public struct Grant: Sendable {
        /// For `GmailScanner`. Lasts until someone cancels it.
        public let key: String
        let access: String
        let session: URLSession

        /// Whose mailbox it is.
        public func address() async throws -> String {
            try await GmailScanner(access: access, session: session).address()
        }
    }

    /// Trades what the page handed back for a lasting key.
    public func finish(_ callback: URL, session: URLSession = .privateSession) async throws -> Grant {
        let answer = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { answer.first { $0.name == name }?.value }
        // Anything can open a link with this scheme. Only Google's answer to this very question counts.
        guard value("state") == state else { throw Failure.unreadable }
        guard let code = value("code") else { throw value("error") == "access_denied" ? Failure.notAllowed : Failure.unreadable }
        let tokens = try await Self.tokens([
            "client_id": clientID, "code": code, "code_verifier": verifier, "grant_type": "authorization_code", "redirect_uri": redirect
        ], session: session)
        // The box for reading mail can be left empty.
        guard let key = tokens.refresh_token, tokens.scope?.split(separator: " ").contains(Substring(Self.scope)) == true else { throw Failure.notAllowed }
        return Grant(key: key, access: tokens.access_token, session: session)
    }

    /// Tells Google to forget a key. Best effort: the person can do it on Google's site too.
    public static func signOut(key: String, session: URLSession = .privateSession) async {
        guard var request = try? request("https://oauth2.googleapis.com/revoke", ["token": key]) else { return }
        // Signing in again waits for this.
        request.timeoutInterval = 10
        _ = try? await session.data(for: request, delegate: SameHostOnly())
    }

    static func access(clientID: String, key: String, session: URLSession) async throws -> String {
        try await tokens(["client_id": clientID, "refresh_token": key, "grant_type": "refresh_token"], session: session).access_token
    }

    // MARK: Requests

    private struct Tokens: Decodable {
        let access_token: String
        let refresh_token: String?
        let scope: String?
    }

    private struct Refusal: Decodable { let error: String }

    private static func tokens(_ fields: [String: String], session: URLSession) async throws -> Tokens {
        let (data, response) = try await session.data(for: request("https://oauth2.googleapis.com/token", fields), delegate: SameHostOnly())
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            guard let tokens = try? JSONDecoder().decode(Tokens.self, from: data) else { throw Failure.unreadable }
            return tokens
        case 429, 500...599: throw Failure.busy
        default: throw (try? JSONDecoder().decode(Refusal.self, from: data))?.error == "invalid_grant" ? Failure.signedOut : Failure.unreadable
        }
    }

    private static func request(_ address: String, _ fields: [String: String]) throws -> URLRequest {
        guard let url = URL(string: address) else { throw Failure.unreadable }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form(fields).utf8)
        return request
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func form(_ fields: [String: String]) -> String {
        fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")" }.joined(separator: "&")
    }

    private static func random() -> String {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64URL
    }
}

extension Data {
    /// The way web addresses and Gmail write it.
    var base64URL: String {
        base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    init?(base64URL text: String) {
        let plain = text.replacing("-", with: "+").replacing("_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}
