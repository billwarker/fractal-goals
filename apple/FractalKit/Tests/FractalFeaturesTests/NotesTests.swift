import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

@MainActor
@Suite("The notes timeline, as NoteTimeline and NoteCard word it")
struct NotesTests {
    @Test func notesGroupByDayInTheUsersTimezone() {
        let zone = TimeZone(identifier: "America/Toronto")!
        let now = ISO8601DateFormatter().date(from: "2026-11-25T15:00:00Z")!
        let notes: [JSONValue] = [
            ["id": "a", "created_at": "2026-11-25T14:00:00Z"],
            ["id": "b", "created_at": "2026-11-25T03:00:00Z"],  // Nov 24 in Toronto
            ["id": "c", "created_at": "2026-11-20T12:00:00Z"],
        ]
        let groups = NotesModel.group(notes, timeZone: zone, now: now)
        #expect(groups.map(\.date) == ["Today · Wednesday, November 25, 2026", "Yesterday · Tuesday, November 24, 2026",
                                        "Friday, November 20, 2026"])
    }

    @Test func labelsReadAsTheWebsDo() {
        #expect(NotesModel.typeLabel(["note_type": "session_note"]) == "Session")
        #expect(NotesModel.typeLabel(["context_type": "activity_instance", "set_index": 1]) == "Activity Set")
        #expect(NotesModel.typeLabel(["note_type_label": "Goal Review Note"]) == "Goal Review")
        #expect(NotesModel.kindLabel(["note_type": "goal_completion_note"]) == "Goal Completion")
        #expect(NotesModel.carryForwardLabel(["carry_forward": "pending", "context_type": "session"]) == "Pinned to next session")
        #expect(NotesModel.carryForwardLabel(["carry_forward": "delivered", "activity_definition_name": "Scales"])
            == "Carried to next Scales")
    }
}

@Suite("The Notes feed's display context and timeline, as the server and NoteTimeline give them")
struct NoteDisplayTests {
    static let sources = NoteDisplaySources(
        sessions: ["s": ["id": "s", "name": "Daily practice", "session_start": "2026-11-24T13:30:00Z", "template_id": "t",
                         "attributes": ["session_data": ["template_name": "Daily practice"]],
                         "activity_instances": [["id": "i", "completed": true, "sets": [
                             ["id": "set1", "metrics": [["value": 160, "unit": "bpm", "name": "Tempo"], ["value": 4, "unit": "reps"]]],
                             ["id": "set2", "metrics": [["value": 164, "unit": "bpm"]]],
                         ]]]]],
        goals: ["r": ["id": "r", "name": "Play jazz", "type": "UltimateGoal"],
                "m": ["id": "m", "name": "Harmony", "type": "LongTermGoal", "parent_id": "r"],
                "g": ["id": "g", "name": "Improvise", "type": "MidTermGoal", "parent_id": "m", "completed": true]],
        activities: ["a": ["id": "a", "name": "Scale practice"]],
        programs: ["p": ["id": "p", "name": "Winter block", "blocks": [
            ["id": "b2", "start_date": "2026-12-01", "end_date": "2026-12-31", "color": "#222222"],
            ["id": "b1", "start_date": "2026-11-01", "end_date": "2026-11-30", "color": "#111111"],
        ]]],
        templates: ["t": ["id": "t", "name": "Daily practice", "template_data": ["template_color": "#8b6fff"]]])

    @Test func notesGainTheContextTheServerAdds() {
        let goal = Self.sources.enrich(["id": "n", "context_type": "goal", "goal_id": "g"])
        #expect(goal["goal_name"]?.string == "Improvise")
        #expect(goal["goal_completed"]?.bool == true)
        #expect(goal["goal_path"]?.array?.compactMap(\.string) == ["Play jazz", "Harmony"])

        let set = Self.sources.enrich(["id": "n", "context_type": "activity_instance", "session_id": "s",
                                       "activity_instance_id": "i", "activity_set_id": "set1", "activity_definition_id": "a"])
        #expect(set["session_template_name"]?.string == "Daily practice")
        #expect(set["session_template_color"]?.string == "#8b6fff")
        #expect(set["activity_definition_name"]?.string == "Scale practice")
        #expect(NoteCardContent.setMetrics(set["set_metrics"]?.array) == "160 bpm · 4 reps")
        #expect(set["instance_sets"]?.array?.count == 2)

        let program = Self.sources.enrich(["id": "n", "context_type": "program_date", "program_id": "p", "calendar_date": "2026-11-20"])
        #expect(program["program_color"]?.string == "#111111")
        #expect(program["block_color"]?.string == "#111111")
    }

    @Test func cardsHeadAndLabelThemselvesAsTheWebDoes() {
        let goal = NoteCardContent(note: Self.sources.enrich(["id": "n", "context_type": "goal", "goal_id": "g",
                                                              "note_type": "goal_note", "root_id": "r"]))
        #expect(goal.heading == .goal(name: "Improvise", prefix: nil, reviewStatus: nil))
        #expect(goal.typeLabel == "Goal")
        #expect(goal.goalPath == "Play jazz › Harmony")
        #expect(goal.link == nil)

        let fractal = NoteCardContent(note: ["id": "n", "context_type": "root", "note_type": "fractal_note"])
        #expect(fractal.heading == .text("Fractal"))
        #expect(fractal.typeLabel == "Fractal")
        #expect(fractal.badges.isEmpty)

        let session = NoteCardContent(note: ["id": "n", "context_type": "session", "note_type": "session_note", "session_id": "s",
                                             "carry_forward": "pending"], suppressSession: true)
        #expect(session.heading == .text("Session note"))
        #expect(session.typeLabel == nil)
        #expect(session.pin == "Pinned to next session")
        #expect(session.carryAction == "Unpin from next session")
    }

    @Test func aDaySplitsIntoSessionRunsAndLoneNotes() {
        let notes: [JSONValue] = [
            ["id": "1", "session_id": "s", "activity_instance_id": "i", "session_template_name": "Daily practice"],
            ["id": "2", "session_id": "s", "activity_instance_id": "i"],
            ["id": "3", "session_id": "s"],
            ["id": "4", "context_type": "root"],
            ["id": "5", "session_id": "s"],
        ]
        let rows = NoteTimelineDay.rows(notes)
        #expect(rows.count == 3)
        guard case .session(let group) = rows[0] else { Issue.record("Expected a session run"); return }
        #expect(group.name == "Daily practice")
        #expect(group.runs.map(\.notes.count) == [2, 1])
        #expect(group.count == 3)
    }
}

@Test func aNullReviewIsNoReview() {
    let note = NoteCardContent(note: ["id": "n", "context_type": "root", "note_type": "fractal_note", "review_data": nil])
    #expect(note.review == nil)
    #expect(note.heading == .text("Fractal"))
}
