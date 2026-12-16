import FractalAPI
import Testing
@testable import FractalFeatures

@Suite("The header's session action, as NavigationSessionAction.jsx shows it")
struct HeaderTests {
    func session(_ id: String, created: String, completed: Bool = false, paused: Bool = false) -> (id: String, data: JSONValue) {
        (id, ["completed": .bool(completed), "is_paused": .bool(paused), "attributes": ["created_at": .string(created)]])
    }

    @Test func noSessionOpenOffersToAddOne() {
        #expect(HeaderModel.active([session("a", created: "2026-11-01", completed: true)]) == nil)
    }

    @Test func theEarliestOpenSessionIsTheOneInProgress() {
        let active = HeaderModel.active([
            session("later", created: "2026-11-03"),
            session("done", created: "2026-11-01", completed: true),
            session("first", created: "2026-11-02", paused: true),
        ])
        #expect(active == HeaderModel.ActiveSession(id: "first", paused: true))
    }
}
