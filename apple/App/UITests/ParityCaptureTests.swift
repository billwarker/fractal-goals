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
        // A goal's detail panel, and its Notes tab.
        app.staticTexts["Improvise over ii–V–I"].firstMatch.tap()
        sleep(2)
        save("goal", to: directory)
        app.buttons["Notes"].firstMatch.tap()
        sleep(1)
        save("goal-notes", to: directory)
        app.buttons["Timeline"].firstMatch.tap()
        sleep(2)
        save("goal-timeline", to: directory)
        app.buttons["Activities"].firstMatch.tap()
        sleep(2)
        save("goal-activities", to: directory)
        app.buttons["+ Associate Activities"].firstMatch.tap()
        sleep(1)
        save("goal-activities-picker", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Details"].firstMatch.tap()
        app.buttons["Options"].firstMatch.swipeLeft()
        app.buttons["Mark Complete"].firstMatch.tap()
        sleep(1)
        save("goal-complete", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Options"].firstMatch.tap()
        sleep(1)
        save("goal-options", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Edit"].firstMatch.tap()
        sleep(1)
        save("goal-edit", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["+ Add Child Goal"].firstMatch.tap()
        sleep(1)
        save("goal-create", to: directory)
        app.buttons["← Back"].firstMatch.tap()
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons["Tree"].firstMatch.tap()
        sleep(2)
        save("goals-tree", to: directory)
        app.buttons["Hierarchy"].firstMatch.tap()
        sleep(1)
        for (tab, name) in [("SESSIONS", "sessions"), ("NOTES", "notes")] {
            app.buttons[tab].firstMatch.tap()
            sleep(2)
            save(name, to: directory)
            // A screen further down, for the lists.
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -600)),
                         withVelocity: 400, thenHoldForDuration: 0.3)
            sleep(1)
            save("\(name)-2", to: directory)
            // The filter pane, and its first picker.
            do {
                app.buttons["Show Filters"].firstMatch.tap()
                sleep(1)
                save("\(name)-pane", to: directory)
                let choose = app.buttons["Choose Activities"].firstMatch
                let sheet = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                sheet.press(forDuration: 0.05, thenDragTo: sheet.withOffset(CGVector(dx: 0, dy: -500)),
                            withVelocity: 400, thenHoldForDuration: 0.3)
                sleep(1)
                save("\(name)-pane2", to: directory)
                choose.tap()
                sleep(1)
                save("\(name)-activities", to: directory)
                app.buttons["Cancel"].firstMatch.tap()
                app.buttons["Hide filters panel"].firstMatch.tap()
                sleep(1)
            }
        }
    }

    /// Session Detail: the newest session, scrolled, and its Details and Progress panes.
    func testCaptureSessionDetail() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        app.launch()
        let field = app.textFields["Username or Email"]
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText("sweep_admin")
            let password = app.secureTextFields["Password"]
            password.tap()
            password.typeText("SweepAdmin123!")
            app.buttons["LOG IN"].tap()
        }
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        sleep(2)
        app.buttons["SESSIONS"].firstMatch.tap()
        sleep(2)
        app.buttons["Daily practice"].firstMatch.tap()
        sleep(3)
        save("session", to: directory)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for index in 1...3 {
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -500)),
                         withVelocity: 400, thenHoldForDuration: 0.3)
            sleep(1)
            save("session-\(index)", to: directory)
        }
        app.buttons["Details"].firstMatch.tap()
        sleep(2)
        save("session-details", to: directory)
        app.buttons["Progress"].firstMatch.tap()
        sleep(3)
        save("session-progress", to: directory)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        // Programs: the month, a day's sheet, and the sidebar.
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        sleep(3)
        save("programs", to: directory)
        app.buttons["Show Sidebar"].firstMatch.tap()
        sleep(1)
        save("programs-sidebar", to: directory)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Friday, November 20'")).firstMatch.tap()
        sleep(1)
        save("programs-day", to: directory)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons["Select Days"].firstMatch.tap()
        for day in ["Friday, November 20", "Sunday, November 22", "Monday, November 30"] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", day)).firstMatch.tap()
        }
        sleep(1)
        save("programs-select", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Continuous"].firstMatch.tap()
        sleep(2)
        save("programs-continuous", to: directory)
        app.buttons["Continuous"].firstMatch.tap()
        app.buttons["Days"].firstMatch.tap()
        sleep(1)
        save("programs-days", to: directory)
        app.buttons["Calendar"].firstMatch.tap()
        app.buttons["Program Options"].firstMatch.tap()
        sleep(1)
        save("programs-options", to: directory)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tuesday, November 24'")).firstMatch.tap()
        sleep(2)
        save("programs-day-detail", to: directory)
    }

    /// The dropdowns: the fractal switcher, and today's day status on Programs (FGDropdown).
    func testCaptureTheDropdowns() throws {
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
        fractal.tap()
        sleep(2)
        app.buttons["Switch fractal"].firstMatch.tap()
        sleep(1)
        save("dropdown-switcher", to: directory)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        sleep(1)
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        sleep(3)
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d"
        let today = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", formatter.string(from: Date()))).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.tap()
        sleep(2)
        app.buttons["Change status"].firstMatch.tap()
        sleep(1)
        save("dropdown-day-status", to: directory)
    }

    /// The data apple/scripts/parity-extras.mjs adds: a session in progress with a circuit, a goal's saved
    /// chart, and a planned program day.
    func testCaptureExtras() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        app.launch()
        let field = app.textFields["Username or Email"]
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText("sweep_admin")
            let password = app.secureTextFields["Password"]
            password.tap()
            password.typeText("SweepAdmin123!")
            app.buttons["LOG IN"].tap()
        }
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        sleep(2)
        app.buttons["SESSION IN PROGRESS"].firstMatch.tap()
        sleep(3)
        save("extras-session", to: directory)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for index in 1...6 {
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -500)), withVelocity: 400, thenHoldForDuration: 0.3)
            sleep(1)
            save("extras-session-\(index)", to: directory)
        }
        app.buttons["GOALS"].firstMatch.tap()
        sleep(2)
        app.staticTexts["Improvise over ii–V–I"].firstMatch.tap()
        sleep(3)
        save("extras-goal", to: directory)
        app.buttons["Close"].firstMatch.tap()
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        sleep(3)
        app.buttons["Days"].firstMatch.tap()
        sleep(3)
        save("extras-days", to: directory)
    }

    /// Create Session (with no session running): the sources, a template chosen, a quick session with an activity.
    func testCaptureCreateSession() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        app.launch()
        let field = app.textFields["Username or Email"]
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText("sweep_admin")
            let password = app.secureTextFields["Password"]
            password.tap()
            password.typeText("SweepAdmin123!")
            app.buttons["LOG IN"].tap()
        }
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        sleep(2)
        app.buttons["+ ADD SESSION"].firstMatch.tap()
        sleep(3)
        save("cs-start", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "sections")).firstMatch.tap()
        sleep(1)
        save("cs-template", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Quick Session")).firstMatch.tap()
        sleep(1)
        save("cs-quick", to: directory)
        app.buttons["+ Add activity"].firstMatch.tap()
        sleep(1)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Scale practice")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Apply'")).firstMatch.tap()
        sleep(1)
        save("cs-quick-activity", to: directory)
    }

    /// Manage Activities (and its builder), Manage Session Templates (and its builder), and Analytics.
    func testCaptureCatalogue() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        app.launch()
        let field = app.textFields["Username or Email"]
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText("sweep_admin")
            let password = app.secureTextFields["Password"]
            password.tap()
            password.typeText("SweepAdmin123!")
            app.buttons["LOG IN"].tap()
        }
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        sleep(2)
        app.buttons["SESSIONS"].firstMatch.tap()
        sleep(2)
        app.buttons["Manage Activities"].firstMatch.tap()
        sleep(3)
        save("activities", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Scale practice")).firstMatch.tap()
        sleep(2)
        save("activity-builder", to: directory)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        app.buttons["Activity Circuits"].firstMatch.tap()
        sleep(2)
        save("circuits", to: directory)
        app.buttons["SESSIONS"].firstMatch.tap()
        sleep(2)
        app.buttons["Manage Session Templates"].firstMatch.tap()
        sleep(3)
        save("templates", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Daily practice")).firstMatch.tap()
        sleep(2)
        save("template-builder", to: directory)
        app.buttons["Close"].firstMatch.tap()
        sleep(1)
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        let analytics = app.buttons["ANALYTICS"].firstMatch
        for _ in 0..<3 where !analytics.isHittable {
            header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        }
        analytics.tap()
        sleep(3)
        save("analytics", to: directory)
        for (category, chart, name) in [("Sessions", "Summary Stats", "an-session-stats"), ("Sessions", "Session Trends", "an-session-trends"),
                                        ("Goals", "Completion Rate", "an-goal-rate"), ("Sessions", "Streak Timeline", "an-streaks")] {
            let home = app.buttons["Analytics home"].firstMatch
            if home.exists { home.tap(); sleep(1) }
            app.buttons[category].firstMatch.tap()
            sleep(1)
            app.buttons[chart].firstMatch.tap()
            sleep(3)
            save(name, to: directory)
        }
        let home = app.buttons["Analytics home"].firstMatch
        if home.exists { home.tap(); sleep(1) }
        app.buttons["Sessions"].firstMatch.tap()
        sleep(1)
        app.buttons["Session Trends"].firstMatch.tap()
        sleep(2)
        app.buttons["Show Sidebar"].firstMatch.tap()
        sleep(2)
        save("an-sidebar", to: directory)
        app.buttons["Session template"].firstMatch.tap()
        sleep(1)
        app.buttons["Daily practice"].firstMatch.tap()
        sleep(1)
        save("an-sidebar-filter", to: directory)
        app.buttons["Hide filters panel"].firstMatch.tap()
        sleep(2)
        save("an-filtered", to: directory)
        app.buttons["Saved Analytics"].firstMatch.tap()
        sleep(2)
        save("an-saved", to: directory)
        app.buttons["Open"].firstMatch.tap()
        sleep(4)
        save("an-saved-view", to: directory)
    }

    /// Settings: the section list, then General, Account and Cloud Storage.
    func testCaptureSettings() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = "http://127.0.0.1:8012"
        app.launch()
        let field = app.textFields["Username or Email"]
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText("sweep_admin")
            let password = app.secureTextFields["Password"]
            password.tap()
            password.typeText("SweepAdmin123!")
            app.buttons["LOG IN"].tap()
        }
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        sleep(2)
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        let settings = app.buttons["SETTINGS"].firstMatch
        for _ in 0..<3 where !settings.isHittable {
            header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        }
        settings.tap()
        sleep(3)
        save("settings-general", to: directory)
        app.buttons["All settings"].firstMatch.tap()
        sleep(1)
        save("settings", to: directory)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for (label, name, pages) in [("Account", "account", 4), ("Cloud Storage", "storage", 1)] {
            app.staticTexts[label].firstMatch.tap()
            sleep(3)
            save("settings-\(name)", to: directory)
            for page in stride(from: 1, to: pages, by: 1) {
                middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -500)), withVelocity: 400, thenHoldForDuration: 0.3)
                sleep(1)
                save("settings-\(name)-\(page)", to: directory)
            }
            app.buttons["All settings"].firstMatch.tap()
            sleep(1)
        }
    }

    private func save(_ name: String, to directory: String) {
        let url = URL(fileURLWithPath: directory).appendingPathComponent("app-\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
