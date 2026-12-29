import XCTest

/// Creating a goal under another, step by step, then deleting it and taking that back, against the test server's
/// showcase account. `TEST_RUNNER_JOURNEY_DIR` names a folder to also save each screen to.
final class GoalCreateDeleteTests: XCTestCase {
    private let parent = "Improvise over ii–V–I"

    override func setUp() { continueAfterFailure = false }

    /// The open goal: the tree it covers has buttons of the same names.
    private func panel(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["goal-detail"].firstMatch }

    private func openParent(theme: String? = nil) -> XCUIApplication {
        let app = XCUIApplication.showcase(theme: theme, start: "/\(UITestServer.showcaseRootId)/goals")
        tap(app.buttons[parent], "the parent in the tree")
        // Once the panel has stopped sliding, so taps land on what they name.
        XCTAssertTrue(panel(app).buttons["+ Add Child Goal"].waitForExistence(timeout: 15))
        app.settle()
        shot("0-goal\(theme ?? "")", app)
        return app
    }

    private func tap(_ element: XCUIElement, _ what: String? = nil) {
        XCTAssertTrue(element.firstMatch.waitForExistence(timeout: 15), what ?? "\(element)")
        element.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func starting(_ text: String, in query: XCUIElementQuery) -> XCUIElement {
        query.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    private func shot(_ name: String, _ app: XCUIApplication) {
        guard let directory = ProcessInfo.processInfo.environment["JOURNEY_DIR"] else { return }
        app.settle(limit: 2)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: directory).appending(path: "\(name).png"))
    }

    private func type(_ text: String, in field: XCUIElement, _ app: XCUIApplication) {
        tap(field)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the software keyboard")
        field.typeText(text)
        tap(app.buttons["Done"])
    }

    /// Buttons in a row share it equally.
    private func assertEven(_ buttons: [XCUIElement], line: UInt = #line) {
        let widths = buttons.map { $0.firstMatch.frame.width }
        XCTAssertLessThanOrEqual((widths.max() ?? 0) - (widths.min() ?? 0), 1, "\(widths)", line: line)
    }

    func testCreateSequenceDeleteAndUndo() {
        let app = openParent()
        let name = "Journey goal \(UUID().uuidString.prefix(6))"
        tap(panel(app).buttons["+ Add Child Goal"])
        shot("1-details", app)

        // Going on with nothing filled in stays at Details and says what's missing.
        tap(panel(app).buttons["Completion"])
        XCTAssertTrue(panel(app).buttons["Details, needs attention"].waitForExistence(timeout: 10))
        shot("3-details-error", app)
        if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        type(name, in: app.textFields["Name"].firstMatch, app)
        let description = app.descendants(matching: .any).matching(NSPredicate(
            format: "elementType IN %@ AND label == 'Description'",
            [XCUIElement.ElementType.textField, .textView].map { NSNumber(value: $0.rawValue) })).firstMatch
        type("Written by the journey test", in: description, app)
        shot("4-details-filled", app)

        tap(starting("Next: Activities", in: panel(app).buttons))
        shot("5-activities", app)
        tap(starting("Skip", in: panel(app).buttons))
        shot("6-completion", app)
        tap(starting("Skip", in: panel(app).buttons))
        shot("7-sequence", app)
        let add = starting("Add ", in: panel(app).buttons.matching(NSPredicate(format: "label != 'Add next sibling' AND label != 'Add child goal'")))
        if add.exists {
            tap(add)
            shot("8-sequence-added", app)
        }
        tap(panel(app).buttons["Create"])

        // Finish returns to the parent, which lists the new goal; it is also in the tree.
        XCTAssertTrue(panel(app).buttons["+ Add Child Goal"].waitForExistence(timeout: 20))
        shot("9-created", app)
        tap(panel(app).buttons["Close"])
        tap(app.buttons[name], "the new goal in the tree")
        tap(panel(app).buttons["Options"])
        shot("10-options", app)
        tap(starting("Delete Goal", in: panel(app).buttons))
        shot("11-delete", app)
        let delete = panel(app).buttons["Delete Goal"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        let confirm = app.textFields["Type delete to confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertFalse(delete.isEnabled)
        type("delete", in: confirm, app)
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: delete)
        wait(for: [ready], timeout: 10)
        tap(delete)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons[name].waitForNonExistence(timeout: 10))
        shot("12-deleted", app)
        tap(app.buttons["Undo"])
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 15), "the goal back in the tree")
        shot("13-restored", app)
    }

    func testActivitiesAndDiscard() {
        let app = openParent(theme: "dark")
        tap(panel(app).buttons["Activities"])
        shot("20-goal-activities", app)
        tap(panel(app).buttons["+ Associate Activities"])
        shot("21-goal-associate", app)
        assertEven([panel(app).buttons["Cancel"], panel(app).buttons["Clear"], starting("Add Selected", in: panel(app).buttons)])
        tap(panel(app).buttons["Cancel"])
        tap(panel(app).buttons["Details"])

        // An untouched form closes at once; one with something in it asks.
        tap(panel(app).buttons["+ Add Child Goal"])
        shot("22-details-dark", app)
        tap(panel(app).buttons["Cancel"])
        tap(panel(app).buttons["+ Add Child Goal"])
        type("Half written", in: app.textFields["Name"].firstMatch, app)
        tap(panel(app).buttons["Cancel"])
        XCTAssertTrue(app.staticTexts["Discard this goal?"].waitForExistence(timeout: 10))
        shot("23-discard", app)
        tap(app.buttons["Keep editing"])
        XCTAssertEqual(app.textFields["Name"].firstMatch.value as? String, "Half written")
        tap(panel(app).buttons["Sequence"])
        shot("24-sequence-dark", app)
        tap(panel(app).buttons["Activities"])
        shot("25-activities-dark", app)
        let buttons = panel(app).buttons
        assertEven([buttons["← Back"], starting("Skip", in: buttons), buttons["Create"]])

        // The picker's buttons are part of its card, in reach before the list is scrolled, and work there.
        let add = starting("Add Selected", in: buttons), chevron = buttons["Minimize activity selector"]
        XCTAssertLessThanOrEqual(add.frame.maxY, buttons["Create"].frame.minY)
        XCTAssertLessThan(chevron.frame.minY, app.staticTexts["Available Activities & Groups"].firstMatch.frame.maxY)
        tap(starting("Select ", in: buttons))
        XCTAssertTrue(add.isEnabled)
        shot("26-activities-picked", app)
        tap(starting("Clear", in: buttons))
        XCTAssertFalse(add.isEnabled)
        tap(chevron)
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
    }

    func testTheFractalsOwnGoalPointsToDeletingTheFractal() {
        let app = XCUIApplication.showcase(start: "/\(UITestServer.showcaseRootId)/goals")
        tap(app.buttons["Play jazz guitar at a jam session"], "the root in the tree")
        tap(panel(app).buttons["Options"])
        shot("30-root-options", app)
        XCTAssertFalse(panel(app).buttons["Delete Goal"].exists)
    }
}
