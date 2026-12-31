import XCTest

/// End-to-end journeys against scripts/browser_test_server.py (port 8012, the sweep showcase seed, plus
/// apple/scripts/parity-extras.mjs): each acts in the app, then checks the server saw it, then puts
/// the seed back. Offline journeys take the app offline with the UI-testing network switch.
@MainActor
final class JourneyTests: XCTestCase {
    nonisolated static let base = URL(string: UITestServer.url + "/api/")!
    static let root = UITestServer.showcaseRootId
    var app: XCUIApplication!
    var token = ""

    override func setUp() async throws {
        continueAfterFailure = false
        token = try await Self.login()
        app = XCUIApplication()
    }

    // MARK: Journeys

    /// Goal Detail: complete a goal, see the server record it, then mark it incomplete again.
    func testCompleteAndUncompleteAGoal() async throws {
        let goalId = "sweep-goal-ii-v-i"
        try await reset(goal: goalId)
        openFractal()
        app.descendants(matching: .any)["Improvise over ii–V–I"].firstMatch.tap()
        tapFooter("Mark Complete")
        tap("Complete Goal")
        try await waitFor("the goal to be completed") { try await self.goal(goalId)["completed"] as? Bool == true }
        tapFooter("Mark Incomplete")
        tap("Mark Incomplete")
        try await waitFor("the goal to be incomplete") { try await self.goal(goalId)["completed"] as? Bool == false }
    }

    /// A child goal added offline is queued on the phone and reaches the server on reconnecting.
    func testAddAChildGoalOfflineThenReconnect() async throws {
        let name = "Offline child \(Int(Date().timeIntervalSince1970))"
        openFractal()
        setNetwork(offline: true)
        app.descendants(matching: .any)["Improvise over ii–V–I"].firstMatch.tap()
        // Goal Detail's own: the tree behind it has a "+ Add Child Goal" link on every row.
        let add = goalDetail.buttons.matching(NSPredicate(format: "label BEGINSWITH '+ Add Child'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        goalDetail.buttons["Options"].firstMatch.swipeLeft()
        sleep(1)
        add.tap()
        let level = app.buttons["Short Term Goal"].firstMatch
        if level.waitForExistence(timeout: 3) { level.tap() }
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        // Return puts the keyboard away; Goal Detail's footer, with Create, steps aside while it's up.
        field.typeText(name + "\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard should go away")
        tap("Create")
        sleep(2)
        let created = try await goals().contains { $0["name"] as? String == name }
        XCTAssertFalse(created, "nothing should reach the server while offline")
        setNetwork(offline: false)
        try await waitFor("the child goal to sync") { try await self.goals().contains { $0["name"] as? String == name } }
        if let id = try await goals().first(where: { $0["name"] as? String == name })?["id"] as? String {
            _ = try await request("DELETE", "\(Self.root)/goals/\(id)")
        }
    }

    /// A session run offline (an activity's timer started) is saved on reconnecting.
    func testRunASessionOfflineThenReconnect() async throws {
        try await setCircuitPractice(open: true)
        let session = try await sessionInProgress()
        let sessionId = try XCTUnwrap(session["id"] as? String)
        let instanceIds = ((session["activity_instances"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        for id in instanceIds { try await resetTimer(id, session: sessionId) }
        openFractal()
        setNetwork(offline: true)
        app.buttons["SESSION IN PROGRESS"].firstMatch.tap()
        sleep(2)
        let start = app.buttons.matching(NSPredicate(format: "label == 'Start timer'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        sleep(3)
        let early = try await request("GET", "\(Self.root)/sessions/\(sessionId)") as? [String: Any]
        XCTAssertFalse(((early?["activity_instances"] as? [[String: Any]]) ?? []).contains { $0["time_start"] as? String != nil },
                       "nothing should reach the server while offline")
        setNetwork(offline: false)
        try await waitFor("the timer start to sync") {
            let fresh = try await self.request("GET", "\(Self.root)/sessions/\(sessionId)") as? [String: Any]
            let instances = (fresh?["activity_instances"] as? [[String: Any]]) ?? []
            return instances.contains { $0["time_start"] as? String != nil }
        }
        for id in instanceIds { try await resetTimer(id, session: sessionId) }
    }

    /// Session Detail: a tap on an activity card's body, not its name, chooses it (handleActivityCardClick),
    /// as the phone first showed it didn't (apple/dogfood.md, 2026-12-01).
    func testTapAnActivityCardToChooseIt() {
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = UITestServer.url
        app.launchEnvironment["FRACTAL_UI_START"] = "/\(Self.root)/session/sweep-session-0"
        app.launch()
        app.signInIfNeeded(expecting: nil)
        let options = app.buttons["Scale practice options"].firstMatch
        // The name is a button to VoiceOver (it chooses the activity); its frame is the name's text.
        let card = app.buttons["Scale practice"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        XCTAssertFalse(options.exists, "no activity is chosen yet")
        // The blank of the header to the right of the name (before the remove ×): the card itself, not a control.
        card.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: 110, dy: 0)).tap()
        XCTAssertTrue(options.waitForExistence(timeout: 5), "tapping the card's body chooses the activity")
    }

    /// Session Detail: an activity added to a session in progress, from the add-activity selector. Opening that
    /// selector crashed the app (a button asking for a specimen the web never measured; apple/dogfood.md, 2026-12-04).
    func testAddAnActivityToARunningSession() async throws {
        // The session in progress the test data keeps open (the showcase's own sessions end as the days pass).
        try await setCircuitPractice(open: true)
        let session = try await sessionInProgress()
        let sessionId = try XCTUnwrap(session["id"] as? String)
        let instances = { () async throws -> [String] in
            let session = try await self.request("GET", "\(Self.root)/sessions/\(sessionId)") as? [String: Any]
            return ((session?["activity_instances"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        }
        let before = Set(try await instances())
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = UITestServer.url
        app.launchEnvironment["FRACTAL_UI_START"] = "/\(Self.root)/session/\(sessionId)"
        app.launch()
        app.signInIfNeeded(expecting: nil)
        tap("+ Add Activity", timeout: 20)
        let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Select Transcription'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 10), "the activity selector opens")
        choice.tap()
        try await waitFor("the added activity on the server") { try await Set(instances()).subtracting(before).count == 1 }
        for id in try await Set(instances()).subtracting(before) {
            _ = try await request("DELETE", "\(Self.root)/sessions/\(sessionId)/activities/\(id)")
        }
    }

    /// The header's fractal icon switches to another fractal's Goals. It didn't: the kept main pages stayed on the
    /// first fractal (apple/dogfood.md, 2026-12-04).
    func testSwitchFractalFromTheHeader() async throws {
        // The showcase account's second fractal (its free tier allows no more).
        let name = "Hold a conversation in Spanish"
        openFractal()
        let switcher = app.buttons["Switch fractal"].firstMatch
        XCTAssertTrue(switcher.waitForExistence(timeout: 20))
        switcher.tap()
        let target = app.buttons.matching(NSPredicate(format: "label ==[c] %@", name)).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10), "the other fractal is offered")
        target.tap()
        // The tree's goals are buttons (each opens its goal), named by the goal.
        XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 20), "the other fractal's tree shows")
        XCTAssertFalse(app.buttons["Play jazz guitar at a jam session"].firstMatch.exists, "the first fractal's tree is gone")
    }

    /// Programs: today's day marked complete from its sheet.
    func testMarkAProgramDayComplete() async throws {
        openFractal()
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.09))
        header.press(forDuration: 0.05, thenDragTo: header.withOffset(CGVector(dx: -250, dy: 0)), withVelocity: 400, thenHoldForDuration: 0.2)
        app.buttons["PROGRAMS"].firstMatch.tap()
        sleep(3)
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        let today = formatter.string(from: Date())
        let cell = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", today)).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        cell.tap()
        sleep(2)
        tap("Change status")
        tap("Mark complete")
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let key = day.string(from: Date())
        try await waitFor("the server to record the day complete") { try await self.manualStatus(on: key) == "complete" }
        // As on the web, the day's status trigger says it's manually complete (and shows the check).
        let trigger = app.buttons["Change status"].firstMatch
        XCTAssertTrue(trigger.waitForExistence(timeout: 10))
        XCTAssertEqual(trigger.value as? String, "Manual complete", "the day shows as manually complete")
        // Back to automatic, so the seed is as it was.
        tap("Change status")
        tap("Use automatic status")
        try await waitFor("the day back on automatic") { try await self.manualStatus(on: key) == nil }
    }

    /// Create Session: a template started online opens the new session.
    func testStartASessionFromATemplate() async throws {
        try await setCircuitPractice(open: false)
        let before = try await sessionIds()
        openFractal()
        tap("+ ADD SESSION")
        chooseTemplate()
        tap("Create Session")
        XCTAssertTrue(app.buttons["Details"].firstMatch.waitForExistence(timeout: 20), "the new session opens")
        try await waitFor("the session on the server") { try await self.sessionIds().subtracting(before).count == 1 }
        try await cleanUp(sessionsNotIn: before)
    }

    /// Create Session offline: the template's session starts on the phone and reaches the server on reconnecting.
    func testStartASessionOfflineThenReconnect() async throws {
        try await setCircuitPractice(open: false)
        let before = try await sessionIds()
        openFractal()
        tap("+ ADD SESSION")
        chooseTemplate()
        setNetwork(offline: true)
        tap("Create Session")
        XCTAssertTrue(app.buttons["Details"].firstMatch.waitForExistence(timeout: 20), "the session opens offline")
        let early = try await sessionIds().subtracting(before)
        XCTAssertTrue(early.isEmpty, "nothing should reach the server while offline")
        setNetwork(offline: false)
        try await waitFor("the started session to sync") { try await self.sessionIds().subtracting(before).count == 1 }
        try await cleanUp(sessionsNotIn: before)
    }

    /// A quick session completed offline is kept on the phone and saved on reconnecting.
    func testLogAQuickSessionOfflineThenReconnect() async throws {
        try await setCircuitPractice(open: false)
        let before = try await sessionIds()
        openFractal()
        tap("+ ADD SESSION")
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Quick Session")).firstMatch.tap()
        tap("+ Add activity")
        // The activities open in place, as on the web; choosing one adds it.
        let transcription = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Select Transcription'")).firstMatch
        XCTAssertTrue(transcription.waitForExistence(timeout: 5), "the activity picker")
        transcription.tap()
        setNetwork(offline: true)
        tap("Complete Session")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Quick session saved on this device'")).firstMatch
            .waitForExistence(timeout: 10))
        let early = try await sessionIds().subtracting(before)
        XCTAssertTrue(early.isEmpty, "nothing should reach the server while offline")
        setNetwork(offline: false)
        try await waitFor("the quick session to sync") { try await self.sessionIds().subtracting(before).count == 1 }
        try await cleanUp(sessionsNotIn: before)
    }

    @MainActor
    func testSessionDetailFlows() async throws {
        try await setCircuitPractice(open: true)
        openFractal()
        let activeSession = app.buttons["SESSION IN PROGRESS"].firstMatch
        XCTAssertTrue(activeSession.waitForExistence(timeout: 10), "SESSION IN PROGRESS button")
        activeSession.tap()
        sleep(2)

        // 1. Add Activity picker + Activity Circuits tab create action
        tap("+ Add Activity")
        XCTAssertTrue(app.buttons["Activity Circuits"].firstMatch.waitForExistence(timeout: 5), "Activity Circuits tab")
        app.buttons["Activity Circuits"].firstMatch.tap()
        XCTAssertTrue(app.buttons["+ Create New Activity Circuit"].firstMatch.waitForExistence(timeout: 5), "Create New Activity Circuit button")
        tap("Close activity picker")

        // 2. Progress pane -> expand chart in place -> close back to Progress
        tap("Progress")
        let expand = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Expand chart")).firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 10), "Expand chart button")
        expand.tap()
        // The expanded chart's header names its way back, as the web's ExpandedProgressChart does.
        XCTAssertTrue(app.buttons["Back to session"].firstMatch.waitForExistence(timeout: 5), "Back to session")
        tap("Back to session")
        XCTAssertTrue(app.buttons["Close panel"].firstMatch.waitForExistence(timeout: 5), "Progress pane reopened")
        tap("Close panel")

        // 3. Reorder rail on the session
        let moveDown = app.buttons["Move down"].firstMatch
        if moveDown.waitForExistence(timeout: 5) && moveDown.isEnabled {
            moveDown.tap()
            sleep(1)
            let moveUp = app.buttons["Move up"].firstMatch
            if moveUp.waitForExistence(timeout: 5) && moveUp.isEnabled {
                moveUp.tap()
                sleep(1)
            }
        }

        // 4. Session Notes + Note options -> Manage/Attach media menu item
        tap("Details")
        tap("Session Notes")
        if app.buttons["Note options"].firstMatch.waitForExistence(timeout: 5) {
            app.buttons["Note options"].firstMatch.tap()
            let mediaItem = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "Manage attachments", "Attach pictures, video or audio")).firstMatch
            XCTAssertTrue(mediaItem.waitForExistence(timeout: 5), "Attachments menu item on note options")
        }
    }

    // MARK: App steps

    private func chooseTemplate() {
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "sections")).firstMatch
        if !card.waitForExistence(timeout: 5) {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "From Template")).firstMatch.tap()
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        sleep(1)
    }

    private func openFractal() {
        app.launchArguments = ["--ui-testing"]
        app.launchEnvironment["FRACTAL_API_URL"] = UITestServer.url
        app.launch()
        app.signInIfNeeded()
        app.staticTexts["Play jazz guitar at a jam session"].firstMatch.tap()
        sleep(2)
    }

    private func setNetwork(offline: Bool) {
        let name = offline ? "com.fractalgoals.uitest.offline" : "com.fractalgoals.uitest.online"
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
        sleep(1)
    }

    /// Goal Detail's footer scrolls sideways; brings `label` into view and taps it.
    /// The open Goal Detail (GoalsView), apart from the goals tree behind it.
    private var goalDetail: XCUIElement { app.descendants(matching: .any)["goal-detail"].firstMatch }

    private func tapFooter(_ label: String) {
        XCTAssertTrue(goalDetail.buttons["Options"].firstMatch.waitForExistence(timeout: 10))
        goalDetail.buttons["Options"].firstMatch.swipeLeft()
        sleep(1)
        let button = goalDetail.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(label) in the footer")
        button.tap()
        sleep(1)
    }

    @MainActor
    private func tap(_ label: String, timeout: TimeInterval = 10) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), label)
        button.tap()
        sleep(1)
    }

    // MARK: Server

    nonisolated static func login() async throws -> String {
        var request = URLRequest(url: base.appending(path: "auth/login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["username_or_email": "sweep_admin", "password": "SweepAdmin123!"])
        let (data, _) = try await URLSession.shared.data(for: request)
        let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (body?["token"] as? String) ?? (body?["access_token"] as? String) ?? ""
    }

    @discardableResult
    func request(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Any? {
        var request = URLRequest(url: URL(string: path, relativeTo: Self.base)!.absoluteURL)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, _) = try await URLSession.shared.data(for: request)
        return data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data)
    }

    func goal(_ id: String) async throws -> [String: Any] {
        let value = try await request("GET", "\(Self.root)/goals/\(id)") as? [String: Any] ?? [:]
        return (value["attributes"] as? [String: Any]).map { value.merging($0) { first, _ in first } } ?? value
    }

    func goals() async throws -> [[String: Any]] {
        func flatten(_ node: [String: Any]) -> [[String: Any]] {
            [node] + ((node["children"] as? [[String: Any]]) ?? []).flatMap(flatten)
        }
        let tree = try await request("GET", "\(Self.root)/goals") as? [String: Any] ?? [:]
        return flatten(tree)
    }

    func reset(goal id: String) async throws {
        if try await goal(id)["completed"] as? Bool == true {
            _ = try await request("PATCH", "\(Self.root)/goals/\(id)/complete", ["completed": false])
        }
    }

    /// The app's own timer reset (SessionOps .reset): the instance's times cleared.
    func resetTimer(_ instanceId: String, session sessionId: String) async throws {
        try await request("PUT", "\(Self.root)/activity-instances/\(instanceId)", [
            "session_id": sessionId, "time_start": NSNull(), "time_stop": NSNull(), "duration_seconds": NSNull(),
            "target_duration_seconds": NSNull(), "completed": false,
        ])
    }

    func manualStatus(on day: String) async throws -> String? {
        let feed = try await request("GET", "\(Self.root)/programs/calendar-feed?range_start=\(day)&range_end=\(day)&timezone=\(TimeZone.current.identifier)")
            as? [String: Any]
        let days = (feed?["program_days"] as? [[String: Any]]) ?? []
        return days.first { $0["date"] as? String == day }?["manual_status"] as? String
    }

    func sessionIds() async throws -> Set<String> {
        let list = try await request("GET", "\(Self.root)/sessions?limit=200") as? [String: Any]
        return Set(((list?["sessions"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String })
    }

    /// Deletes the sessions a journey made, then reopens the seeded session in progress.
    func cleanUp(sessionsNotIn before: Set<String>) async throws {
        for id in try await sessionIds().subtracting(before) { try await request("DELETE", "\(Self.root)/sessions/\(id)") }
        try await setCircuitPractice(open: true)
    }

    /// parity-extras.mjs's "Circuit practice", left running for the captures; closed while a journey creates sessions.
    func setCircuitPractice(open: Bool) async throws {
        let list = try await request("GET", "\(Self.root)/sessions?limit=200") as? [String: Any]
        guard let id = ((list?["sessions"] as? [[String: Any]]) ?? []).first(where: { $0["name"] as? String == "Circuit practice" })?["id"] as? String
        else { return }
        try await request("PUT", "\(Self.root)/sessions/\(id)", ["completed": !open])
    }

    func sessionInProgress() async throws -> [String: Any] {
        let list = try await request("GET", "\(Self.root)/sessions") as? [String: Any]
        let sessions = (list?["sessions"] as? [[String: Any]]) ?? []
        let open = try XCTUnwrap(sessions.first { $0["name"] as? String == "Circuit practice" }, "run apple/scripts/parity-extras.mjs first")
        return try await request("GET", "\(Self.root)/sessions/\(open["id"] as? String ?? "")") as? [String: Any] ?? open
    }

    func waitFor(_ what: String, timeout: TimeInterval = 60, _ condition: () async throws -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if try await condition() { return }
            try await Task.sleep(for: .seconds(2))
        }
        XCTFail("Timed out waiting for \(what)")
    }
}
