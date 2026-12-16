import XCTest

/// The test server the UI tests run against: scripts/browser_test_server.py on 8012, or the one
/// `TEST_RUNNER_PARITY_BASE_URL` names (a second server, started with BROWSER_SERVER_PORT).
enum UITestServer: Sendable {
    nonisolated static let url = ProcessInfo.processInfo.environment["PARITY_BASE_URL"] ?? "http://127.0.0.1:8012"
    nonisolated static let showcaseRootId = "00000000-0000-4000-8000-000000000001"
}

/// The app as the UI tests launch it: against the test server, signed in as the showcase account. The session
/// is kept between launches (FileCredentialStore), so only the first launch of a run signs in.
extension XCUIApplication {
    /// `start` opens straight at a page by its web path (`/<showcaseRootId>/programs`), skipping the
    /// fractal list.
    static func showcase(theme: String? = nil, start: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = UITestServer.url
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
            // At a page: the form when the saved session has gone, otherwise the page's header.
            let header = buttons["Switch fractal"].firstMatch
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline && !header.exists && !field.exists { usleep(100_000) }
            if field.exists {
                signIn(field)
                _ = header.waitForExistence(timeout: timeout)
            }
            return
        }
        let fractal = staticTexts[expecting].firstMatch
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline && !fractal.exists && !field.exists { usleep(250_000) }
        if field.exists { signIn(field) }
        XCTAssertTrue(fractal.waitForExistence(timeout: timeout), "the showcase fractals")
    }

    /// Waits until the screen stops changing (a sheet settling, a list filling in), up to `limit` seconds,
    /// instead of sleeping for a fixed time.
    func settle(limit: TimeInterval = 3) {
        var last = XCUIScreen.main.screenshot().pngRepresentation
        let deadline = Date().addingTimeInterval(limit)
        while Date() < deadline {
            usleep(250_000)
            let now = XCUIScreen.main.screenshot().pngRepresentation
            if now == last { return }
            last = now
        }
    }

    /// Starts again at a page, in a theme, in the running app (UITestControl's open link): no relaunch.
    func openPage(_ path: String, theme: String) {
        var link = URLComponents(string: "fractalgoals://ui-test/open")!
        link.queryItems = [URLQueryItem(name: "path", value: path), URLQueryItem(name: "theme", value: theme)]
        // The screens are built again for each link: wait for the new ones, not the last page's.
        let page = descendants(matching: .any)["ui-test.page"].firstMatch
        let before = page.exists ? page.value as? String : nil
        open(link.url!)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline && (!page.exists || page.value as? String == before) { usleep(100_000) }
        _ = buttons["Switch fractal"].firstMatch.waitForExistence(timeout: 15)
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
