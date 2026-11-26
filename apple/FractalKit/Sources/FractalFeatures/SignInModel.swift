import FractalAPI
import Foundation
import Observation

/// The sign-in and sign-up form, as components/modals/AuthModal.jsx: the same fields, checks and
/// messages. The device always stays signed in, so there is no "Remember me".
@MainActor
@Observable
public final class SignInModel {
    public enum Mode { case logIn, signUp }

    public var mode: Mode = .logIn
    public var usernameOrEmail = ""
    public var username = ""
    public var email = ""
    public var inviteKey = ""
    public var password = ""
    public var acceptedTerms = false
    public private(set) var touched: Set<String> = []
    public private(set) var generalError: String?
    public private(set) var notice: String?
    public private(set) var isSubmitting = false
    public private(set) var isSendingReset = false

    let app: AppModel
    let legal: LegalVersions

    public init(app: AppModel, legal: LegalVersions, inviteKey: String? = nil, email: String? = nil) {
        self.app = app
        self.legal = legal
        // An invite link opens sign-up with its key (and email) filled in.
        if let inviteKey {
            mode = .signUp
            self.inviteKey = inviteKey
            if let email { self.email = email }
        }
    }

    public var title: String { mode == .logIn ? "WELCOME BACK" : "CREATE AN ACCOUNT" }
    public var submitLabel: String { isSubmitting ? "PROCESSING..." : (mode == .logIn ? "LOG IN" : "CREATE") }
    public var canSubmit: Bool { app.isOnline && !isSubmitting && (mode == .logIn || acceptedTerms) }
    public var offlineMessage: String? {
        app.isOnline ? nil : "You're offline. Connect to \(mode == .logIn ? "log in" : "create an account")."
    }

    public var errors: [String: String] {
        var errors: [String: String] = [:]
        if mode == .logIn {
            if usernameOrEmail.isEmpty { errors["usernameOrEmail"] = "Required" }
            if password.isEmpty { errors["password"] = "Required" }
        } else {
            if username.isEmpty { errors["username"] = "Required" }
            if email.isEmpty { errors["email"] = "Required" }
            if inviteKey.isEmpty { errors["inviteKey"] = "Required" }
            if password.isEmpty {
                errors["password"] = "Required"
            } else if password.count < 8 {
                errors["password"] = "Must be at least 8 characters"
            }
            if !acceptedTerms { errors["acceptedTerms"] = "Required to create an account" }
        }
        return errors
    }

    /// The field's error once it has been left (or a submit tried), as the web form shows it.
    public func error(_ field: String) -> String? { touched.contains(field) ? errors[field] : nil }

    public func leave(_ field: String) { touched.insert(field) }

    public func toggleMode() {
        mode = mode == .logIn ? .signUp : .logIn
        generalError = nil
    }

    public func submit() async {
        touched.formUnion(["usernameOrEmail", "password", "username", "email", "inviteKey", "acceptedTerms"])
        guard errors.isEmpty, canSubmit else { return }
        generalError = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            if mode == .logIn {
                try await app.signIn(identifier: usernameOrEmail, password: password)
                return
            }
            let body: JSONValue = [
                "username": .string(username), "email": .string(email), "password": .string(password),
                "invite_key": .string(inviteKey), "accepted_terms": .bool(acceptedTerms),
                "terms_version": .string(legal.terms), "privacy_version": .string(legal.privacy),
            ]
            _ = try await app.api.request("POST", "auth/signup", body: try body.data())
            // Straight in with the password just chosen; if that fails, the account still exists.
            do {
                try await app.signIn(identifier: username, password: password)
            } catch {
                let created = username
                mode = .logIn
                usernameOrEmail = created
                password = ""
                notice = "Account created! Please log in."
            }
        } catch let error as APIError {
            generalError = Self.message(for: error)
        } catch {
            generalError = error.localizedDescription
        }
    }

    public func forgotPassword() async {
        generalError = nil
        let address = usernameOrEmail.trimmingCharacters(in: .whitespaces)
        guard address.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil else {
            generalError = "Enter your email address above first."
            return
        }
        isSendingReset = true
        defer { isSendingReset = false }
        do {
            let body: JSONValue = ["email": .string(address)]
            _ = try await app.api.request("POST", "auth/password/forgot", body: try body.data())
            notice = "If that email belongs to an active account, a reset link has been sent."
        } catch {
            generalError = "Could not request a password reset. Please try again."
        }
    }

    public func clearNotice() { notice = nil }

    /// The web form's wording for each kind of failure.
    static func message(for error: APIError) -> String {
        if error.timedOut { return "The server took too long to respond. Please try again in a moment." }
        guard let status = error.status else {
            return "Network Error: Unable to reach the server. Please check your connection."
        }
        let fields = error.details
        if status >= 500 {
            return fields["error"]?.string ?? "Server Error: Something went wrong. Please try again later."
        }
        if let details = fields["details"] {
            if let list = details.array {
                return list.map { "\($0["field"]?.string ?? ""): \($0["message"]?.string ?? "")" }.joined(separator: ", ")
            }
            return fields["error"]?.string ?? ((try? details.data()).map { String(decoding: $0, as: UTF8.self) } ?? "")
        }
        return fields["error"]?.string ?? error.message
    }
}

/// The versions of the Terms and Privacy Policy this build shows, read from the documents it bundles
/// (client/src/content/legal/*.md), so consent is recorded against what was actually shown.
public struct LegalVersions: Sendable, Equatable {
    public let terms: String
    public let privacy: String

    public init(terms: String, privacy: String) {
        self.terms = terms
        self.privacy = privacy
    }

    /// Reads `version:` from each document's front comment.
    public init?(termsDocument: URL?, privacyDocument: URL?) {
        guard let terms = termsDocument.flatMap(Self.version), let privacy = privacyDocument.flatMap(Self.version) else {
            return nil
        }
        self.init(terms: terms, privacy: privacy)
    }

    static func version(_ url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.split(separator: "\n").prefix(6).first { $0.hasPrefix("version:") }
            .map { $0.dropFirst("version:".count).trimmingCharacters(in: .whitespaces) }
    }
}
