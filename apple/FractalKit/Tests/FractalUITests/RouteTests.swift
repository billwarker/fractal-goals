import Testing
@testable import FractalUI

@Suite("Web paths open native screens where there is one")
struct RouteTests {
    @Test func linksMapToNativeScreens() {
        #expect(Route.page("/r/session/s1?activityInstanceId=i1") == .session(rootId: "r", sessionId: "s1", instanceId: "i1"))
        #expect(Route.page("/r/sessions?quickSessionId=q") == .session(rootId: "r", sessionId: "q"))
        #expect(Route.page("/r/programs") == .programs(rootId: "r"))
        #expect(Route.page("/r/programs/p1") == .program(rootId: "r", programId: "p1"))
        #expect(Route.page("/r/goals?goal=g1") == .goal(rootId: "r", goalId: "g1"))
        #expect(Route.page("/r/goals") == .goals(rootId: "r"))
        #expect(Route.page("/r/analytics") == .analytics(rootId: "r"))
        #expect(Route.page("/r/manage-activities") == .activities(rootId: "r"))
        #expect(Route.page("/r/create-session") == .createSession(rootId: "r"))
        #expect(Route.page("/r/create-session?source=quick") == .createSession(rootId: "r", source: "quick"))
        #expect(Route.page("/r/manage-session-templates") == .templates(rootId: "r"))
        #expect(Route.page("/r/goals?settings=account") == .settings(rootId: "r", section: "account"))
        #expect(Route.page("/?settings=general") == .settings(rootId: nil, section: "general"))
        #expect(Route.page("/r/goals?settings=sync") == .web("/r/goals?settings=sync"))
    }
}
