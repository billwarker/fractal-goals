import XCTest

/// A block card in the Programs sidebar, tapped as a finger would (the recipes' runner activates controls, which
/// can't reach empty space), against the test server's showcase account.
final class ProgramBlockCardTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testEmptySpaceOpensABlockAndOnlyTheChevronClosesIt() {
        let app = XCUIApplication.showcase(theme: nil, start: "/\(UITestServer.showcaseRootId)/programs")
        let sidebar = app.buttons["Show Sidebar"].firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: 15))
        sidebar.tap()
        // The seed's later block starts collapsed.
        let expand = app.buttons["Expand Repertoire"].firstMatch, collapse = app.buttons["Collapse Repertoire"].firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 15))
        // Below the active block, which starts open: clear of the sheet's footer.
        app.swipeUp()
        app.settle()
        tapBeside(expand)
        XCTAssertTrue(collapse.waitForExistence(timeout: 5), "empty space opens the card")
        app.settle()
        tapBeside(collapse)
        XCTAssertFalse(expand.waitForExistence(timeout: 2), "an open card stays open")
        collapse.tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 5), "the chevron closes it")
    }

    /// The empty space left of the chevron, past the touch margin a button has around it, on the dates' line.
    private func tapBeside(_ chevron: XCUIElement) {
        chevron.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: -40, dy: 32)).tap()
    }
}
