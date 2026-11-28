import FractalAPI
import Testing
@testable import FractalFeatures

@Suite("The Programs calendar's reads, as ProgramCalendarPage draws them")
struct ProgramCalendarTests {
    @Test func monthChunksMergeIntoOneFeed() {
        let october: JSONValue = ["programs": [["id": "p"]], "blocks": [["id": "b"]],
                                  "program_days": [["date": "2026-10-31"]], "completed_session_days": []]
        let november: JSONValue = ["programs": [["id": "p"]], "blocks": [["id": "b"], ["id": "c"]],
                                   "program_days": [["date": "2026-11-01"]], "completed_session_days": [["date": "2026-11-02"]]]
        let feed = ProgramCalendarModel.merge([october, november])
        #expect(feed["programs"]?.array?.count == 1)
        #expect(feed["blocks"]?.array?.count == 2)
        #expect(feed["program_days"]?.array?.count == 2)
        #expect(feed["completed_session_days"]?.array?.count == 1)
    }

    /// getProgramDayStatusSymbol: a chosen status wins, then the evaluated state, then closed or not.
    @Test func dayMarks() {
        #expect(ProgramCalendarModel.status(["scheduled": true, "automatic_state": "scheduled_met"]) == .complete)
        #expect(ProgramCalendarModel.status(["scheduled": true, "automatic_state": "scheduled_missed", "closed": true]) == .missed)
        #expect(ProgramCalendarModel.status(["scheduled": true, "automatic_state": "scheduled_pending", "closed": false]) == .scheduled)
        #expect(ProgramCalendarModel.status(["scheduled": true, "manual_status": "rest", "closed": true]) == .rest)
        #expect(ProgramCalendarModel.status(["scheduled": false, "automatic_state": "rest"]) == nil)
        #expect(ProgramCalendarModel.status(["scheduled": false, "manual_status": "complete"]) == .complete)
    }
}
