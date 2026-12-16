import XCTest

/// Speed on a production-sized account (scripts/browser_large_seed.py, on its own server): each page from its
/// link to its content, Goal Detail, choosing an activity, Create Session, and what the app does while idle.
/// The app times itself (FractalAPI's Perf) into FRACTAL_PERF_LOG; this test marks its phases in the same file,
/// and apple/scripts/perf-report.mjs reads it against apple/performance-budget.json. Run it with
/// apple/scripts/perf-run.sh.
@MainActor
final class PerformanceTests: XCTestCase {
    static let root = UITestServer.showcaseRootId
    /// The large seed's newest session (one a day for three years).
    static let session = "large-session-1094"
    static let runs = 5
    /// The large seed's 2,000-goal fractal (scripts/browser_large_seed.py LARGE_TREE_ROOT_ID).
    static let largeTree = "large-tree-root"
    let app = XCUIApplication()
    let log = ProcessInfo.processInfo.environment["FRACTAL_PERF_LOG"] ?? ""

    override func setUp() async throws {
        continueAfterFailure = true
    }

    func testSpeedOnALargeAccount() throws {
        try XCTSkipIf(log.isEmpty, "Run through apple/scripts/perf-run.sh, which starts the large seed and reads the timings.")
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = UITestServer.url
        app.launchEnvironment["FRACTAL_PERF_LOG"] = log
        if let glow = ProcessInfo.processInfo.environment["FRACTAL_EDGE_GLOW"], !glow.isEmpty {
            app.launchEnvironment["FRACTAL_EDGE_GLOW"] = glow
        }
        phase("launch")
        app.launch()
        app.signInIfNeeded(timeout: 600)
        // The first download is the whole account: wait for the tree to hold it.
        let shown = count("page")
        app.openPage("/\(Self.root)/goals", theme: "light")
        XCTAssertTrue(wait(for: "page", after: shown, timeout: 600), "the large seed's goals")
        phase("first-sync")
        sleep(5)

        phase("pages")
        for _ in 0..<Self.runs {
            for page in ["goals", "sessions", "notes", "programs", "session/\(Self.session)"] {
                let before = count("page")
                app.openPage("/\(Self.root)/\(page)", theme: "light")
                XCTAssertTrue(wait(for: "page", after: before), "\(page) shows its content")
            }
        }

        // Switching with the header's tabs: the pages kept from before show at once.
        phase("switch")
        app.openPage("/\(Self.root)/goals", theme: "light")
        for _ in 0..<Self.runs {
            for tab in ["SESSIONS", "NOTES", "GOALS"] {
                let before = count("page")
                app.buttons[tab].firstMatch.tap()
                XCTAssertTrue(wait(for: "page", after: before), "\(tab) shows its content")
            }
        }

        phase("goal-detail")
        // By link (`/goals?goal=`): the tree's nodes are too small to tap reliably when it's zoomed to fit.
        for run in 0..<Self.runs {
            let before = count("goal-detail")
            app.openPage("/\(Self.root)/goals?goal=large-g1-\(run % 5)", theme: "light")
            XCTAssertTrue(wait(for: "goal-detail", after: before), "Goal Detail reads its details")
        }

        phase("select-activity")
        app.openPage("/\(Self.root)/session/\(Self.session)", theme: "light")
        let names = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Practice Drill' AND NOT (label ENDSWITH ' options')"))
        XCTAssertTrue(names.firstMatch.waitForExistence(timeout: 15))
        for run in 0..<Self.runs * 2 {
            let before = count("select-activity")
            // The activity's name: the card takes the tap (JourneyTests covers its blank areas).
            names.element(boundBy: run % 2).tap()
            XCTAssertTrue(wait(for: "select-activity", after: before), "tapping a card chooses it")
        }

        // Three of the 15s polls, sitting on a session: what the app does when nothing happens.
        phase("idle-start")
        sleep(46)
        phase("idle-end")

        phase("create-session")
        for _ in 0..<3 {
            let before = count("create-session")
            app.openPage("/\(Self.root)/goals", theme: "light")
            app.buttons["+ ADD SESSION"].firstMatch.tap()
            let template = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'sections'")).firstMatch
            if !template.waitForExistence(timeout: 5) {
                app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'From Template'")).firstMatch.tap()
            }
            XCTAssertTrue(template.waitForExistence(timeout: 10))
            template.tap()
            app.buttons["Create Session"].firstMatch.tap()
            XCTAssertTrue(wait(for: "create-session", after: before, timeout: 60), "the new session opens")
        }
        phase("done")
    }

    /// Panning and zooming a 2,000-goal fractal, on its own so the other phases' troubles can't stop it.
    func testGoalsTreeGesturesOnALargeFractal() throws {
        try XCTSkipIf(log.isEmpty, "Run through apple/scripts/perf-run.sh, which starts the large seed and reads the timings.")
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = UITestServer.url
        app.launchEnvironment["FRACTAL_PERF_LOG"] = log
        if let glow = ProcessInfo.processInfo.environment["FRACTAL_EDGE_GLOW"], !glow.isEmpty {
            app.launchEnvironment["FRACTAL_EDGE_GLOW"] = glow
        }
        app.launch()
        app.signInIfNeeded(timeout: 600)
        let shown = count("page")
        app.openPage("/\(Self.largeTree)/goals", theme: "dark")
        XCTAssertTrue(wait(for: "page", after: shown, timeout: 600), "the 2,000-goal tree after the first sync")
        sleep(5)
        // Dark (the glows on), in each view: the app logs each gesture's frame times (FrameMonitor). The tree is
        // opened by link three times more, for page:goals-large.
        phase("goals-gestures")
        for _ in 0..<3 {
            let before = count("page")
            app.openPage("/\(Self.largeTree)/goals", theme: "dark")
            XCTAssertTrue(wait(for: "page", after: before, timeout: 120), "the 2,000-goal tree shows")
        }
        let canvas = app.windows.firstMatch
        for mode in ["Hierarchy", "Tree"] {
            chooseView(mode)
            sleep(2)
            for _ in 0..<Self.runs {
                canvas.swipeUp()
                canvas.swipeDown()
            }
            for _ in 0..<Self.runs {
                canvas.pinch(withScale: 2.5, velocity: 2)
                canvas.pinch(withScale: 0.4, velocity: -2)
            }
        }
        chooseView("Hierarchy")
        phase("done")
    }

    /// The Goals page's view, from its View Settings modal (tapped again if a busy first frame swallowed the tap).
    private func chooseView(_ mode: String) {
        let button = app.buttons["View Settings"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 30), "the Goals page's View Settings button")
        // A radio (ViewToggleTabs semantics="radio"): any element by its label.
        let option = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", mode)).firstMatch
        for _ in 0..<3 where !option.exists {
            button.tap()
            _ = option.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(option.exists, "View Settings offers \(mode)")
        option.tap()
        app.buttons["Close"].firstMatch.tap()
    }

    /// A goal in the tree, by its name (the node's label starts with it).
    private func goal(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    // MARK: The log

    /// A line of our own in the app's timing log, so the report can tell the phases apart.
    private func phase(_ name: String) {
        let line = "{\"name\":\"phase\",\"detail\":\"\(name)\",\"ms\":0,\"at\":\(Int(Date().timeIntervalSince1970 * 1000))}\n"
        // Appending, as the app does: neither overwrites the other's lines.
        let descriptor = Darwin.open(log, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard descriptor >= 0 else { return }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        handle.write(Data(line.utf8))
    }

    private func count(_ name: String) -> Int {
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.contains("\"name\":\"\(name)\"") }.count
    }

    /// Until the app logs another `name` interval.
    private func wait(for name: String, after before: Int, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if count(name) > before { return true }
            usleep(50_000)
        }
        return false
    }
}
