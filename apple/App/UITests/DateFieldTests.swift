import XCTest

/// The shared date field's calendar (FGDateField), opened while the keyboard is up: the keyboard goes, and the whole
/// month shows on the screen. It once opened as a narrow strip with the month spilling out of it.
final class DateFieldTests: XCTestCase {
    /// Seven day columns need about this much; the strip was under 50.
    private let narrowestMonth: CGFloat = 280

    override func setUp() { continueAfterFailure = false }

    func testTheCalendarOpensWholeFromAFieldWhileTyping() {
        let app = XCUIApplication.showcase(start: "/\(UITestServer.showcaseRootId)/programs")
        tap(app.buttons["Show Sidebar"], in: app)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'New block'")).firstMatch, in: app)
        let name = app.textFields["Block Name"].firstMatch
        tap(name, in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the software keyboard")
        name.typeText("Slow practice")
        // On screen above the keyboard, even on the smallest phone.
        let field = app.buttons["Start Date"].firstMatch
        field.tap()

        let calendar = app.datePickers.firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        app.settle()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard goes")
        XCTAssertGreaterThan(calendar.frame.width, narrowestMonth)
        XCTAssertTrue(app.frame.contains(calendar.frame), "\(calendar.frame) in \(app.frame)")
        // A day in any month other than the one chosen already (choosing that again changes nothing).
        let chosen = (field.value as? String ?? "").contains(" 15,") ? "16" : "15"
        let day = calendar.buttons.matching(NSPredicate(format: "label ENDSWITH %@", " \(chosen)")).firstMatch
        XCTAssertTrue(day.isHittable)
        day.tap()
        XCTAssertTrue(calendar.waitForNonExistence(timeout: 5), "choosing a day closes it")
        XCTAssertTrue((field.value as? String ?? "").contains(" \(chosen),"))
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.firstMatch.waitForExistence(timeout: 15), "\(element)")
        app.settle()
        element.firstMatch.tap()
    }
}
