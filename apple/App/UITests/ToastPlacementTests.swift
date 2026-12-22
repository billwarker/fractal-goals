import XCTest

/// Where the toast sits: at the foot of the screen, or just above the footer of whatever page is showing.
/// `TEST_RUNNER_JOURNEY_DIR` names a folder to also save each screen to.
final class ToastPlacementTests: XCTestCase {
    private let goal = "Improvise over ii–V–I"

    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        guard let directory = ProcessInfo.processInfo.environment["JOURNEY_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: directory).appending(path: "\(name).png"))
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element)")
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func testDeletingAGoalLeavesTheToastAtTheFootOfTheScreen() {
        let app = XCUIApplication.showcase(start: "/\(UITestServer.showcaseRootId)/goals")
        // Programs stays built once visited: its footer, no longer showing, must not hold the toast up.
        app.buttons["PROGRAMS"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Show Sidebar"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["GOALS"].firstMatch.tap()
        tap(app.buttons[goal].firstMatch)
        let panel = app.descendants(matching: .any)["goal-detail"].firstMatch
        XCTAssertTrue(panel.buttons["Options"].waitForExistence(timeout: 15))
        app.settle()
        tap(panel.buttons["Options"].firstMatch)
        tap(panel.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete Goal'")).firstMatch)
        let delete = panel.buttons["Delete Goal"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 15))
        let confirm = app.textFields["Type delete to confirm"].firstMatch
        if confirm.waitForExistence(timeout: 5) {
            tap(confirm)
            confirm.typeText("delete")
            tap(app.buttons["Done"].firstMatch)
        }
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: delete)], timeout: 10)
        tap(delete)

        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 15))
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        usleep(700_000)
        shot("toast-goals")
        let screen = app.windows.firstMatch.frame
        let gap = screen.maxY - undo.frame.maxY

        // On a page with a footer the toast moves up, so the footer's button stays in reach.
        app.buttons["PROGRAMS"].firstMatch.tap()
        let footer = app.buttons["Show Sidebar"].firstMatch
        XCTAssertTrue(footer.waitForExistence(timeout: 5))
        usleep(400_000)
        shot("toast-programs")
        let clear = footer.frame.minY - undo.frame.maxY
        undo.tap()

        // The home indicator's inset, the margin and the toast's own padding; a footer's height would add 60 more.
        XCTAssertLessThan(gap, 80, "\(gap)")
        XCTAssertGreaterThan(clear, 0, "\(clear)")
        XCTAssertLessThan(clear, 60, "\(clear)")
    }
}
