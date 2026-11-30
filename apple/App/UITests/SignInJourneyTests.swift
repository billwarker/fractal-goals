import XCTest

/// The sign-in journey of client/e2e (log in as the seeded browser user), against
/// scripts/browser_test_server.py.
final class SignInJourneyTests: XCTestCase {
    func testSigningInOpensTheApp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        // Signed out, and nothing kept: the other tests' saved session stays the showcase account's.
        app.launchEnvironment["FRACTAL_UI_SESSION"] = "memory"
        app.launch()
        let field = app.textFields["Username or Email"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("browser_user")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("BrowserTest123!")
        app.buttons["LOG IN"].tap()
        // Signed in: the form gives way to the first download, then the app.
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["LOG IN"])
        wait(for: [gone], timeout: 30)
    }
}
