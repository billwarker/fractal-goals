import XCTest

/// The header is one row wider than a phone, as on mobile web: a swipe brings the later sections in.
/// Against scripts/browser_test_server.py with the sweep's showcase account.
final class HeaderScrollTests: XCTestCase {
    func testSwipingTheHeaderShowsTheLaterSections() throws {
        let app = XCUIApplication.showcase()

        let fractal = app.staticTexts["Play jazz guitar at a jam session"].firstMatch
        XCTAssertTrue(fractal.waitForExistence(timeout: 60))
        fractal.tap()

        let goals = app.buttons["GOALS"].firstMatch
        XCTAssertTrue(goals.waitForExistence(timeout: 10))
        let exit = app.buttons.matching(NSPredicate(format: "label ==[c] 'EXIT'")).firstMatch
        // On screen: inside the window (iOS 27's isHittable says no for a visible header button).
        let window = app.windows.firstMatch
        let onScreen = { (element: XCUIElement) in element.exists && window.frame.contains(element.frame) }
        XCTAssertFalse(onScreen(exit), "Exit starts off screen")
        // A finger's drag, slower than swipeLeft's flick, from the fractal switcher across the row; a
        // second drag from a section reaches the end.
        let switcher = app.buttons["Switch fractal"].firstMatch
        drag(from: switcher.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        attach("after-drag", app)
        XCTAssertFalse(onScreen(switcher), "Dragging from the switcher scrolls the row")
        // Further drags along the row (from its right side, on the header's line) reach its end. Not from a
        // particular tab: after the first drag it may already be off screen.
        let row = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0)).withOffset(CGVector(dx: 0, dy: goals.frame.midY))
        for _ in 0..<3 where !onScreen(exit) { drag(from: row) }
        XCTAssertTrue(onScreen(exit), "Dragging again brings Exit in")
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
