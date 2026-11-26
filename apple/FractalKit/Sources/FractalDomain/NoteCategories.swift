/// Note types (derived on the server from a note's context and kind) and how they read. Mirrors
/// client/src/utils/noteTypes.js; the categories are checked against tests/fixtures/note_categories.json.
public enum NoteCategories {
    public struct Category: Sendable, Equatable {
        public let value: String
        public let label: String
        public let contextTypes: [String]
    }

    public static let typeLabels: [String: String] = [
        "fractal_note": "Fractal Note",
        "goal_note": "Goal Note",
        "goal_completion_note": "Goal Completion Note",
        "goal_review_note": "Goal Review Note",
        "session_note": "Session Note",
        "program_note": "Program Note",
        "program_date_note": "Program Date Note",
        "activity_instance_note": "Activity Instance Note",
        "activity_set_note": "Activity Set Note",
        "activity_definition_note": "Activity Definition Note",
        "circuit_run_note": "Activity Circuit Note",
        "circuit_round_note": "Circuit Round Note",
        "note": "Note",
    ]

    /// Badges for explicit note kinds.
    public static let kindLabels: [String: String] = ["goal_completion": "Goal Completion", "goal_review": "Goal Review"]

    /// Note types attached to a goal itself.
    public static let goalNoteTypes: Set<String> = ["goal_note", "goal_completion_note", "goal_review_note"]

    /// Reader-facing categories, by where a note was written.
    public static let categories: [Category] = [
        Category(value: "goals", label: "Goals", contextTypes: ["goal"]),
        Category(value: "sessions", label: "Sessions",
                 contextTypes: ["session", "activity_instance", "circuit_run", "circuit_round"]),
        Category(value: "programs", label: "Programs", contextTypes: ["program", "program_date"]),
    ]

    public static func category(forContext contextType: String?) -> String? {
        guard let contextType else { return nil }
        return categories.first { $0.contextTypes.contains(contextType) }?.value
    }

    /// "1 note" / "4 notes", for delete confirmations.
    public static func notesPhrase(_ count: Int) -> String { "\(count) \(count == 1 ? "note" : "notes")" }
}
