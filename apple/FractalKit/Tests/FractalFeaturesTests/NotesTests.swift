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
