import FractalAPI
import FractalSync
import Foundation
import Testing
@testable import FractalFeatures

private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

@MainActor
@Suite("Sign in, as the web's AuthModal")
struct SignInTests {
    let app = AppModel(configuration: APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "iPhone"),
                       credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)

    @Test func requiredFieldsShowOnceLeft() {
        let form = SignInModel(app: app, legal: LegalVersions(terms: "1", privacy: "1"))
        #expect(form.error("usernameOrEmail") == nil)
        form.leave("usernameOrEmail")
        #expect(form.error("usernameOrEmail") == "Required")
        form.toggleMode()
        form.password = "short"
        form.leave("password")
        #expect(form.error("password") == "Must be at least 8 characters")
        #expect(form.errors["acceptedTerms"] == "Required to create an account")
        #expect(!form.canSubmit)
        form.acceptedTerms = true
        #expect(form.canSubmit)
        #expect(form.title == "CREATE AN ACCOUNT" && form.submitLabel == "CREATE")
    }

    @Test func anInviteOpensSignUpFilledIn() {
        let form = SignInModel(app: app, legal: LegalVersions(terms: "1", privacy: "1"), inviteKey: "fg_invite_x",
                               email: "a@b.co")
        #expect(form.mode == .signUp && form.inviteKey == "fg_invite_x" && form.email == "a@b.co")
    }

    @Test func deepLinksParseInviteAndResetPassword() async {
        let invite = SignInDeepLink.parse(URL(string: "https://my.fractalgoals.com/?invite_key=fg_123&email=test@example.com")!)
        #expect(invite == .invite(key: "fg_123", email: "test@example.com"))
        let reset = SignInDeepLink.parse(URL(string: "https://my.fractalgoals.com/reset-password?token=tok_abc")!)
        #expect(reset == .resetPassword(token: "tok_abc"))
        let customReset = SignInDeepLink.parse(URL(string: "fractalgoals://reset-password?token=tok_xyz")!)
        #expect(customReset == .resetPassword(token: "tok_xyz"))

        let model = ResetPasswordModel(app: app, token: "tok_abc")
        model.password = "short"
        model.confirmPassword = "short"
        #expect(await !model.submit())
        #expect(model.error == "Password must be at least 8 characters long, contain an uppercase letter, and a number.")
        model.password = "StrongPass1"
        model.confirmPassword = "Different1"
        #expect(await !model.submit())
        #expect(model.error == "Passwords do not match.")
    }

    @Test func failuresReadAsTheyDoOnTheWeb() {
        let error = { (status: Int?, body: String) in
            APIError(status: status, message: "x", method: "POST", path: "auth/token", body: Data(body.utf8))
        }
        #expect(SignInModel.message(for: error(nil, "")) == "Network Error: Unable to reach the server. Please check your connection.")
        #expect(SignInModel.message(for: APIError(status: nil, message: "x", method: "POST", path: "auth/token", timedOut: true))
            == "The server took too long to respond. Please try again in a moment.")
        #expect(SignInModel.message(for: error(502, "{}")) == "Server Error: Something went wrong. Please try again later.")
        #expect(SignInModel.message(for: error(401, #"{"error": "Invalid credentials"}"#)) == "Invalid credentials")
        #expect(SignInModel.message(for: error(400, #"{"error": "Bad", "details": [{"field": "email", "message": "is invalid"}]}"#))
            == "email: is invalid")
    }

    @Test func theBundledDocumentsGiveTheVersionsTheWebRecords() throws {
        let legal = repository.appending(path: "client/src/content/legal")
        let versions = try #require(LegalVersions(termsDocument: legal.appending(path: "terms.md"),
                                                  privacyDocument: legal.appending(path: "privacy.md")))
        let web = try String(contentsOf: legal.appending(path: "legalVersions.js"), encoding: .utf8)
        #expect(web.contains("TERMS_VERSION = '\(versions.terms)'"))
        #expect(web.contains("PRIVACY_VERSION = '\(versions.privacy)'"))
    }
}

@Suite("The embedded web app's unsent changes")
struct ShellQueueTests {
    @Test func changesOutliveTheQueueAndAccountsStayApart() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let queue = ShellQueue(directory: directory)
        #expect(try queue.all("me").isEmpty)
        try queue.put("me", "a", #"{"name":"Café"}"#)
        try queue.put("me", "a", #"{"name":"Renamed"}"#)
        try queue.put("me", "b", "{}")
        try queue.delete("me", "b")
        try queue.delete("me", "never there")
        let reopened = ShellQueue(directory: directory)
        #expect(try reopened.all("me") == [#"{"name":"Renamed"}"#])
        #expect(try reopened.all("someone else").isEmpty)
        try queue.put("../../me", "../../a", "{}")
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 2)
        try reopened.clear("me")
        try reopened.clear("me")
        #expect(try reopened.all("me").isEmpty)
    }

    @Test func aDamagedChangeNeverHidesTheOthers() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let queue = ShellQueue(directory: directory)
        try queue.put("me", "good", "{}")
        try Data("{".utf8).write(to: directory.appending(path: ShellQueue.hex("me")).appending(path: "\(ShellQueue.hex("bad")).json"))
        #expect(try queue.all("me") == ["{}"])
    }
}
