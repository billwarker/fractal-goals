import FractalAPI
import Foundation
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

@Suite("The goals a program day's cards show, as programCalendarGoalEvents.js groups them")
struct ProgramDayGoalsTests {
    private let goals: [JSONValue] = [
        ["id": "root", "review": ["next_review_on": "2026-12-30", "status": "upcoming"]],
        ["id": "open", "attributes": ["parent_id": "root", "deadline": "2026-12-30T00:00:00Z"]],
        // Due on the 30th, but done late on the 28th in New York.
        ["id": "done", "completed": true, "completed_at": "2026-12-29T03:00:00Z", "attributes": ["deadline": "2026-12-30"]],
        ["id": "undated", "completed": true, "completed_at": "2026-12-28T15:00:00Z"],
        ["id": "elsewhere", "review": ["next_review_on": "2026-12-30", "status": "due"]],
        ["id": "off", "attributes": ["parent_id": "root"], "review": ["next_review_on": "2026-12-30", "status": "off"]],
    ]

    private func ids(_ date: String) -> [[String]] {
        let lineage = ProgramDayGoals.lineage(of: ["goal_ids": ["open", "off"], "scope_goal_ids": []], goals: goals)
        let groups = ProgramDayGoals.on(date, goals: goals, reviewLineage: lineage, timeZone: TimeZone(identifier: "America/New_York")!)
        return [groups.due, groups.completed, groups.reviews].map { $0.compactMap { $0["id"]?.string } }
    }

    @Test func openGoalsAreDueAndTheProgramsLineageIsReviewed() {
        #expect(ids("2026-12-30") == [["open"], [], ["root"]])
    }

    @Test func completedGoalsSitOnTheDayTheyWereDone() {
        #expect(ids("2026-12-28") == [[], ["done"], []])
    }
}

/// client/src/utils/programDaySessionCredit.js sessionCreditActions.
@Suite("What a session can count toward on a program day")
struct ProgramCreditTests {
    @Test func linkedOrMatchedSessionsCanOnlyBeExcluded() {
        let actions = ProgramCalendarModel.creditActions(["completed": true, "credit": ["source": "linked"]], canEdit: true)
        #expect(actions.map(\.disposition) == ["exclude"])
    }

    @Test func otherSessionsCountAsATemplateAndCanGoBack() {
        let session: JSONValue = ["completed": true, "excluded": true,
                                  "credit_options": [["template_id": "t1", "name": "Daily practice"]]]
        let actions = ProgramCalendarModel.creditActions(session, canEdit: true)
        #expect(actions.map(\.label) == ["Count as Daily practice", "Use automatic credit"])
        #expect(actions.first?.templateId == "t1")
        #expect(ProgramCalendarModel.creditActions(session, canEdit: false).isEmpty)
        #expect(ProgramCalendarModel.creditActions(["completed": false], canEdit: true).isEmpty)
    }

    @Test func programValuesValidateAsTheBuilderDoes() {
        var values = ProgramCalendarModel.ProgramValues()
        values.startDate = "2026-12-10"
        values.endDate = "2026-12-01"
        #expect(Set(values.errors.keys) == ["name", "goals", "dateRange"])
    }
}
