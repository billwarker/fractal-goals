import XCTest

/// Screens captured for comparison with mobile web on the same data: the sweep's showcase account
/// (scripts/browser_showcase_seed.py) on scripts/browser_test_server.py. Runs only when
/// `TEST_RUNNER_PARITY_DIR` names a folder to write to; apple/scripts/parity-capture.sh drives it.
final class ParityCaptureTests: XCTestCase {
    func testCaptureThePracticeScreens() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        app.launch()
        let field = app.textFields["Username or Email"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("sweep_admin")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("SweepAdmin123!")
        app.buttons["LOG IN"].tap()

        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        sleep(1)
        save("selection", to: directory)
        fractal.tap()
        sleep(2)
        save("goals", to: directory)
        for (tab, name) in [("SESSIONS", "sessions"), ("NOTES", "notes")] {
            app.buttons[tab].firstMatch.tap()
            sleep(2)
            save(name, to: directory)
        }
    }

    private func save(_ name: String, to directory: String) {
        let url = URL(fileURLWithPath: directory).appendingPathComponent("app-\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
