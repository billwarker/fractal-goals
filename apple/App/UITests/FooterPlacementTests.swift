import XCTest

/// The bar along the bottom of a page sits just above the home indicator, as mobile web's does
/// (MobilePageFooter.module.css: 12 pt and the safe area under its button), and stays there after typing.
final class FooterPlacementTests: XCTestCase {
    /// 12 pt of padding and the tallest home indicator inset (34 pt), with a point for rounding.
    private let mostSpaceBelow: CGFloat = 47

    private func spaceBelow(_ button: XCUIElement, in app: XCUIApplication) -> CGFloat {
        XCTAssertTrue(button.waitForExistence(timeout: 20), "\(button)")
        return app.windows.firstMatch.frame.maxY - button.frame.maxY
    }

    private func checkFooters(_ app: XCUIApplication, _ moment: String) {
        for (tab, label) in [("NOTES", "Show Filters"), ("SESSIONS", "Show Filters"),
                             ("PROGRAMS", "Show Sidebar"), ("ANALYTICS", "Show Sidebar")] {
            app.buttons[tab].firstMatch.tap()
            app.settle(limit: 2)
            let button = app.buttons[label].firstMatch
            let space = spaceBelow(button, in: app)
            print("FOOTER \(moment) \(tab) \(space)")
            XCTAssertLessThanOrEqual(space, mostSpaceBelow, "\(tab)'s footer \(moment)")
        }
    }

    /// Types in the field, then leaves it as people do: with the keyboard's Done.
    private func type(in field: XCUIElement, _ app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 10), "\(field)")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the software keyboard")
        field.typeText("a")
        app.buttons["Done"].firstMatch.tap()
        app.settle(limit: 2)
    }

    func testFootersSitAtTheBottomBeforeAndAfterTyping() {
        let app = XCUIApplication.showcase(start: "/\(UITestServer.showcaseRootId)/notes")
        checkFooters(app, "at first")

        // In a page's own pane.
        app.buttons["NOTES"].firstMatch.tap()
        app.buttons["Show Filters"].firstMatch.tap()
        app.settle(limit: 2)
        type(in: app.textFields.firstMatch, app)
        app.buttons["Hide filters panel"].firstMatch.tap()
        app.settle(limit: 2)
        checkFooters(app, "after a search")

        // In a goal's edit form, over the pages.
        app.buttons["GOALS"].firstMatch.tap()
        let goal = app.buttons["Improvise over ii–V–I"].firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 20), "the goal in the tree")
        goal.tap()
        app.settle(limit: 2)
        app.buttons["Edit"].firstMatch.tap()
        type(in: app.textFields.firstMatch, app)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Close"].firstMatch.tap()
        app.settle(limit: 2)
        checkFooters(app, "after a form")
    }
}
