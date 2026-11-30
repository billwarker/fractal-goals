import Testing
@testable import FractalUI

@Suite("Web paths open native screens where there is one")
struct RouteTests {
    @Test func linksMapToNativeScreens() {
        #expect(Route.page("/r/session/s1?activityInstanceId=i1") == .session(rootId: "r", sessionId: "s1", instanceId: "i1"))
        #expect(Route.page("/r/sessions?quickSessionId=q") == .session(rootId: "r", sessionId: "q"))
        #expect(Route.page("/r/programs") == .programs(rootId: "r"))
        #expect(Route.page("/r/sessions") == .sessions(rootId: "r"))
        #expect(Route.page("/r/notes") == .notes(rootId: "r"))
        #expect(Route.page("/r/programs/p1") == .program(rootId: "r", programId: "p1"))
        #expect(Route.page("/r/goals?goal=g1") == .goal(rootId: "r", goalId: "g1"))
        #expect(Route.page("/r/goals?goal=g1&review=n1") == .goal(rootId: "r", goalId: "g1", reviewNoteId: "n1"))
        #expect(Route.page("/r/goals") == .goals(rootId: "r"))
        #expect(Route.page("/r/analytics") == .analytics(rootId: "r"))
        #expect(Route.page("/r/analytics?view=v1") == .analytics(rootId: "r", viewId: "v1"))
        #expect(Route.page("/r/manage-activities") == .activities(rootId: "r"))
        #expect(Route.page("/r/create-session") == .createSession(rootId: "r"))
        #expect(Route.page("/r/create-session?source=quick") == .createSession(rootId: "r", source: "quick"))
        #expect(Route.page("/r/create-session?activities=a1,a2") == .createSession(rootId: "r", activities: ["a1", "a2"]))
        #expect(Route.page("/r/manage-session-templates") == .templates(rootId: "r"))
        #expect(Route.page("/r/goals?settings=account") == .settings(rootId: "r", section: "account"))
        #expect(Route.page("/r/goals?settings=styling") == .settings(rootId: "r", section: "styling"))
        #expect(Route.page("/r/goals?settings=ai-connections") == .settings(rootId: "r", section: "ai-connections"))
        #expect(Route.page("/r/goals?settings=getting-started") == .settings(rootId: "r", section: "getting-started"))
        #expect(Route.page("/?settings=general") == .settings(rootId: nil, section: "general"))
        #expect(Route.page("/r/goals?settings=sync") == .settings(rootId: "r", section: "sync"))
    }
}
