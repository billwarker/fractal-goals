import XCTest

/// Screens captured for comparison with mobile web on the same data: the sweep's showcase account
/// (scripts/browser_showcase_seed.py) on scripts/browser_test_server.py. Runs only when
/// `TEST_RUNNER_PARITY_DIR` names a folder to write to; apple/scripts/parity-capture.sh drives it.
final class ParityCaptureTests: XCTestCase {
    func testCaptureThePracticeScreens() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()

        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        app.settle(limit: 2)
        save("selection", to: directory)
        fractal.tap()
        app.settle(limit: 3)
        save("goals", to: directory)
        // A goal's detail panel, and its Notes tab.
        app.buttons["Improvise over ii–V–I"].firstMatch.tap()
        app.settle(limit: 3)
        save("goal", to: directory)
        app.buttons["Notes"].firstMatch.tap()
        app.settle(limit: 2)
        save("goal-notes", to: directory)
        app.buttons["Timeline"].firstMatch.tap()
        app.settle(limit: 3)
        save("goal-timeline", to: directory)
        app.buttons["Activities"].firstMatch.tap()
        app.settle(limit: 3)
        save("goal-activities", to: directory)
        app.buttons["+ Associate Activities"].firstMatch.tap()
        app.settle(limit: 2)
        save("goal-activities-picker", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Details"].firstMatch.tap()
        app.buttons["Options"].firstMatch.swipeLeft()
        app.buttons["Mark Complete"].firstMatch.tap()
        app.settle(limit: 2)
        save("goal-complete", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Options"].firstMatch.tap()
        app.settle(limit: 2)
        save("goal-options", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Edit"].firstMatch.tap()
        app.settle(limit: 2)
        save("goal-edit", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        // In the panel: the tree it covers has buttons of the same name.
        app.descendants(matching: .any)["goal-detail"].buttons["+ Add Child Goal"].firstMatch.tap()
        app.settle(limit: 2)
        save("goal-create", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons["Tree"].firstMatch.tap()
        app.settle(limit: 3)
        save("goals-tree", to: directory)
        app.buttons["Hierarchy"].firstMatch.tap()
        app.settle(limit: 2)
        for (tab, name) in [("SESSIONS", "sessions"), ("NOTES", "notes")] {
            app.buttons[tab].firstMatch.tap()
            app.settle(limit: 3)
            save(name, to: directory)
            // A screen further down, for the lists.
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -600)),
                         withVelocity: 400, thenHoldForDuration: 0.3)
            app.settle(limit: 2)
            save("\(name)-2", to: directory)
            // The filter pane, and its first picker.
            do {
                app.buttons["Show Filters"].firstMatch.tap()
                app.settle(limit: 2)
                save("\(name)-pane", to: directory)
                let choose = app.buttons["Choose Activities"].firstMatch
                let sheet = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                sheet.press(forDuration: 0.05, thenDragTo: sheet.withOffset(CGVector(dx: 0, dy: -500)),
                            withVelocity: 400, thenHoldForDuration: 0.3)
                app.settle(limit: 2)
                save("\(name)-pane2", to: directory)
                choose.tap()
                app.settle(limit: 2)
                save("\(name)-activities", to: directory)
                app.buttons["Cancel"].firstMatch.tap()
                app.buttons["Hide filters panel"].firstMatch.tap()
                app.settle(limit: 2)
            }
        }
    }

    /// Session Detail: the newest session, scrolled, and its Details and Progress panes.
    func testCaptureSessionDetail() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        app.settle(limit: 3)
        app.buttons["SESSIONS"].firstMatch.tap()
        app.settle(limit: 3)
        app.buttons["Daily practice"].firstMatch.tap()
        app.settle(limit: 4)
        save("session", to: directory)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for index in 1...3 {
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -500)),
                         withVelocity: 400, thenHoldForDuration: 0.3)
            app.settle(limit: 2)
            save("session-\(index)", to: directory)
        }
        app.buttons["Details"].firstMatch.tap()
        app.settle(limit: 3)
        save("session-details", to: directory)
        app.buttons["Progress"].firstMatch.tap()
        app.settle(limit: 4)
        save("session-progress", to: directory)
        app.buttons["Close panel"].firstMatch.tap()
        app.settle(limit: 2)
        // Programs: the month, a day's sheet, and the sidebar.
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        app.settle(limit: 4)
        save("programs", to: directory)
        app.buttons["Show Sidebar"].firstMatch.tap()
        app.settle(limit: 2)
        save("programs-sidebar", to: directory)
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Friday, November 20'")).firstMatch.tap()
        app.settle(limit: 2)
        save("programs-day", to: directory)
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons["Select Days"].firstMatch.tap()
        for day in ["Friday, November 20", "Sunday, November 22", "Monday, November 30"] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", day)).firstMatch.tap()
        }
        app.settle(limit: 2)
        save("programs-select", to: directory)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Continuous"].firstMatch.tap()
        app.settle(limit: 3)
        save("programs-continuous", to: directory)
        app.buttons["Continuous"].firstMatch.tap()
        app.buttons["Days"].firstMatch.tap()
        app.settle(limit: 2)
        save("programs-days", to: directory)
        app.buttons["Calendar"].firstMatch.tap()
        app.buttons["Program Options"].firstMatch.tap()
        app.settle(limit: 2)
        save("programs-options", to: directory)
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tuesday, November 24'")).firstMatch.tap()
        app.settle(limit: 3)
        save("programs-day-detail", to: directory)
    }

    /// The dropdowns: the fractal switcher, and today's day status on Programs (FGDropdown).
    func testCaptureTheDropdowns() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        app.settle(limit: 3)
        app.buttons["Switch fractal"].firstMatch.tap()
        app.settle(limit: 2)
        save("dropdown-switcher", to: directory)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        app.settle(limit: 2)
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        app.settle(limit: 4)
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d"
        let today = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", formatter.string(from: Date()))).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.tap()
        app.settle(limit: 3)
        app.buttons["Change status"].firstMatch.tap()
        app.settle(limit: 2)
        save("dropdown-day-status", to: directory)
    }

    /// The data apple/scripts/parity-extras.mjs adds: a session in progress with a circuit, a goal's saved
    /// chart, and a planned program day.
    func testCaptureExtras() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        app.settle(limit: 3)
        app.buttons["SESSION IN PROGRESS"].firstMatch.tap()
        app.settle(limit: 4)
        save("extras-session", to: directory)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for index in 1...6 {
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -500)), withVelocity: 400, thenHoldForDuration: 0.3)
            app.settle(limit: 2)
            save("extras-session-\(index)", to: directory)
        }
        app.buttons["GOALS"].firstMatch.tap()
        app.settle(limit: 3)
        app.staticTexts["Improvise over ii–V–I"].firstMatch.tap()
        app.settle(limit: 4)
        save("extras-goal", to: directory)
        app.buttons["Close"].firstMatch.tap()
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        app.settle(limit: 4)
        app.buttons["Days"].firstMatch.tap()
        app.settle(limit: 4)
        save("extras-days", to: directory)
    }

    /// Create Session (with no session running): the sources, a template chosen, a quick session with an activity.
    func testCaptureCreateSession() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        app.settle(limit: 3)
        app.buttons["+ ADD SESSION"].firstMatch.tap()
        app.settle(limit: 4)
        save("cs-start", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "sections")).firstMatch.tap()
        app.settle(limit: 2)
        save("cs-template", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Quick Session")).firstMatch.tap()
        app.settle(limit: 2)
        save("cs-quick", to: directory)
        app.buttons["+ Add activity"].firstMatch.tap()
        app.settle(limit: 2)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Scale practice")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Apply'")).firstMatch.tap()
        app.settle(limit: 2)
        save("cs-quick-activity", to: directory)
    }

    /// Manage Activities (and its builder), Manage Session Templates (and its builder), and Analytics.
    func testCaptureCatalogue() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        app.settle(limit: 3)
        app.buttons["SESSIONS"].firstMatch.tap()
        app.settle(limit: 3)
        app.buttons["Manage Activities"].firstMatch.tap()
        app.settle(limit: 4)
        save("activities", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Scale practice")).firstMatch.tap()
        app.settle(limit: 3)
        save("activity-builder", to: directory)
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons["Activity Circuits"].firstMatch.tap()
        app.settle(limit: 3)
        save("circuits", to: directory)
        app.buttons["SESSIONS"].firstMatch.tap()
        app.settle(limit: 3)
        app.buttons["Manage Session Templates"].firstMatch.tap()
        app.settle(limit: 4)
        save("templates", to: directory)
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Daily practice")).firstMatch.tap()
        app.settle(limit: 3)
        save("template-builder", to: directory)
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        let analytics = app.buttons["ANALYTICS"].firstMatch
        for _ in 0..<3 where !analytics.isHittable {
            header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        }
        analytics.tap()
        app.settle(limit: 4)
        save("analytics", to: directory)
        for (category, chart, name) in [("Sessions", "Summary Stats", "an-session-stats"), ("Sessions", "Session Trends", "an-session-trends"),
                                        ("Goals", "Completion Rate", "an-goal-rate"), ("Sessions", "Streak Timeline", "an-streaks")] {
            let home = app.buttons["Analytics home"].firstMatch
            if home.exists { home.tap(); app.settle(limit: 2) }
            app.buttons[category].firstMatch.tap()
            app.settle(limit: 2)
            app.buttons[chart].firstMatch.tap()
            app.settle(limit: 4)
            save(name, to: directory)
        }
        let home = app.buttons["Analytics home"].firstMatch
        if home.exists { home.tap(); app.settle(limit: 2) }
        app.buttons["Sessions"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons["Session Trends"].firstMatch.tap()
        app.settle(limit: 3)
        app.buttons["Show Sidebar"].firstMatch.tap()
        app.settle(limit: 3)
        save("an-sidebar", to: directory)
        app.buttons["Session template"].firstMatch.tap()
        app.settle(limit: 2)
        app.buttons["Daily practice"].firstMatch.tap()
        app.settle(limit: 2)
        save("an-sidebar-filter", to: directory)
        app.buttons["Hide filters panel"].firstMatch.tap()
        app.settle(limit: 3)
        save("an-filtered", to: directory)
        app.buttons["Saved Analytics"].firstMatch.tap()
        app.settle(limit: 3)
        save("an-saved", to: directory)
        app.buttons["Open"].firstMatch.tap()
        app.settle(limit: 5)
        save("an-saved-view", to: directory)
    }

    /// Settings: the section list, then General, Account and Cloud Storage.
    func testCaptureSettings() throws {
        guard let directory = ProcessInfo.processInfo.environment["PARITY_DIR"] else {
            throw XCTSkip("Set TEST_RUNNER_PARITY_DIR to capture")
        }
        let app = XCUIApplication.showcase()
        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()
        app.settle(limit: 3)
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        let settings = app.buttons["SETTINGS"].firstMatch
        for _ in 0..<3 where !settings.isHittable {
            header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        }
        settings.tap()
        app.settle(limit: 4)
        save("settings-general", to: directory)
        app.buttons["All settings"].firstMatch.tap()
        app.settle(limit: 2)
        save("settings", to: directory)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for (label, name, pages) in [("Account", "account", 4), ("Cloud Storage", "storage", 1)] {
            app.staticTexts[label].firstMatch.tap()
            app.settle(limit: 4)
            save("settings-\(name)", to: directory)
            for page in stride(from: 1, to: pages, by: 1) {
                middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -500)), withVelocity: 400, thenHoldForDuration: 0.3)
                app.settle(limit: 2)
                save("settings-\(name)-\(page)", to: directory)
            }
            app.buttons["All settings"].firstMatch.tap()
            app.settle(limit: 2)
        }
    }

    private func save(_ name: String, to directory: String) {
        let url = URL(fileURLWithPath: directory).appendingPathComponent("app-\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
