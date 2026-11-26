import XCTest

/// The header is one row wider than a phone, as on mobile web: a swipe brings the later sections in.
/// Against scripts/browser_test_server.py with the sweep's showcase account.
final class HeaderScrollTests: XCTestCase {
    func testSwipingTheHeaderShowsTheLaterSections() throws {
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

        let goals = app.buttons["GOALS"].firstMatch
        XCTAssertTrue(goals.waitForExistence(timeout: 10))
        let exit = app.buttons["EXIT"].firstMatch
        XCTAssertFalse(exit.isHittable, "Exit starts off screen")
        // A finger's drag, slower than swipeLeft's flick, from the fractal switcher across the row; a
        // second drag from a section reaches the end.
        let switcher = app.buttons["Switch fractal"].firstMatch
        drag(from: switcher.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        attach("after-drag", app)
        XCTAssertFalse(switcher.isHittable, "Dragging from the switcher scrolls the row")
        drag(from: app.buttons["NOTES"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(exit.isHittable, "Dragging again brings Exit in")
    }

    private func drag(from start: XCUICoordinate) {
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -300, dy: 0)),
                    withVelocity: 300, thenHoldForDuration: 0.1)
    }

    private func attach(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["PARITY_DIR"] {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
