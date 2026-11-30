import XCTest

/// The app as the UI tests launch it: against the test server, signed in as the showcase account. The session
/// is kept between launches (FileCredentialStore), so only the first launch of a run signs in.
extension XCUIApplication {
    /// `start` opens straight at a page by its web path (`/sweep-showcase-root/programs`), skipping the
    /// fractal list.
    static func showcase(theme: String? = nil, start: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        if let theme { app.launchEnvironment["FRACTAL_UI_THEME"] = theme }
        if let start { app.launchEnvironment["FRACTAL_UI_START"] = start }
        app.launch()
        if start == nil {
            app.signInIfNeeded()
        } else {
            app.signInIfNeeded(expecting: nil)
        }
        return app
    }

    /// Signs in as the showcase account when the sign-in form shows (a first launch, or an expired session),
    /// then waits for the fractals.
    /// `expecting` is what shows once signed in: the fractal list, or nil when the app opens at a page.
    func signInIfNeeded(expecting: String? = "Play jazz guitar at a jam session", timeout: TimeInterval = 60) {
        let field = textFields["Username or Email"]
        guard let expecting else {
            // At a page: the form shows within moments when the saved session has gone.
            if field.waitForExistence(timeout: 4) { signIn(field) }
            sleep(2)
            return
        }
        let fractal = staticTexts[expecting].firstMatch
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline && !fractal.exists && !field.exists { usleep(250_000) }
        if field.exists { signIn(field) }
        XCTAssertTrue(fractal.waitForExistence(timeout: timeout), "the showcase fractals")
    }

    private func signIn(_ field: XCUIElement) {
        field.tap()
        field.typeText("sweep_admin")
        let password = secureTextFields["Password"]
        password.tap()
        password.typeText("SweepAdmin123!")
        buttons["LOG IN"].tap()
    }
}
