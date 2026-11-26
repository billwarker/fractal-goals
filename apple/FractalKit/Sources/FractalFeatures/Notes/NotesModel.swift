import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The Notes page's timeline with no filters (pages/Notes.jsx, components/notes/NoteTimeline.jsx): newest
/// first, grouped by day in the user's timezone. Edits and deletes queue as the web's do, so they work
/// offline.
@MainActor
@Observable
public final class NotesModel {
    public struct Group: Identifiable, Equatable {
        public let date: String
        public let notes: [JSONValue]
        public var id: String { date }
    }

    public let rootId: String
    public private(set) var groups: [Group] = []
    public private(set) var total = 0
    let app: AppModel

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
    }

    var timeZone: TimeZone {
        let zone = app.user?["timezone"]?.string ?? app.user?["preferences"]?["timezone"]?.string
        return zone.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    public func observe() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await notes in mirror.observe("note", rootId: rootId) {
                let sorted = notes.map(\.data).sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
                total = sorted.count
                groups = Self.group(sorted, timeZone: timeZone)
            }
        } catch {}
    }

    static func group(_ notes: [JSONValue], timeZone: TimeZone, now: Date = Date()) -> [Group] {
        var groups: [Group] = []
        for note in notes {
            let label = dateLabel(note["created_at"]?.string, timeZone: timeZone, now: now)
            if groups.last?.date == label {
                groups[groups.count - 1] = Group(date: label, notes: groups[groups.count - 1].notes + [note])
            } else {
                groups.append(Group(date: label, notes: [note]))
            }
        }
        return groups
    }

    /// "Today · Tuesday, November 25, 2026", "Yesterday · …", else the full date.
    static func dateLabel(_ iso: String?, timeZone: TimeZone, now: Date) -> String {
        guard let iso, let date = SessionCardContent.parseDate(iso) else { return "Unknown date" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = Date.FormatStyle(locale: Locale(identifier: "en_US")).weekday(.wide).month(.wide).day().year()
        style.timeZone = timeZone
        let label = date.formatted(style)
        if calendar.isDate(date, inSameDayAs: now) { return "Today · \(label)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday · \(label)"
        }
        return label
    }

    /// NoteCard's type in its metadata form: "Session", "Goal Completion", "Set #2"…
    public static func typeLabel(_ note: JSONValue) -> String {
        let label = note["note_type_label"]?.string
            ?? NoteCategories.typeLabels[note["note_type"]?.string ?? derivedType(note)] ?? "Note"
        return label.replacing(/\s+Note$/.ignoresCase(), with: "")
    }

    static func derivedType(_ note: JSONValue) -> String {
        switch note["context_type"]?.string {
        case "root": "fractal_note"
        case "goal": "goal_note"
        case "session": "session_note"
        case "program": "program_note"
        case "program_date": "program_date_note"
        case "activity_definition": "activity_definition_note"
        case "activity_instance": note["set_index"]?.number != nil ? "activity_set_note" : "activity_instance_note"
        case let context? where context.hasPrefix("circuit_"): "\(context)_note"
        default: "note"
        }
    }

    public static func kindLabel(_ note: JSONValue) -> String? {
        if let kind = note["note_kind"]?.string, let label = NoteCategories.kindLabels[kind] { return label }
        return note["note_type"]?.string == "goal_completion_note" ? NoteCategories.kindLabels["goal_completion"] : nil
    }

    /// "Pinned to next session" while a next-time pin waits; "Carried to next …" once used.
    public static func carryForwardLabel(_ note: JSONValue) -> String? {
        let target = note["context_type"]?.string == "session" ? "session" : note["activity_definition_name"]?.string ?? "activity"
        switch note["carry_forward"]?.string {
        case "pending": return "Pinned to next \(target)"
        case "delivered": return "Carried to next \(target)"
        default: return nil
        }
    }

    public func time(_ note: JSONValue) -> String {
        guard let date = note["created_at"]?.string.flatMap(SessionCardContent.parseDate) else { return "" }
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = timeZone
        return date.formatted(style)
    }

    public func save(_ note: JSONValue, content: String) async throws {
        guard let draft = RecordOps.noteUpdate(rootId: rootId, note: note, content: content) else { return }
        try await app.submit(draft)
    }

    public func delete(_ note: JSONValue) async throws {
        guard let id = note["id"]?.string else { return }
        try await app.submit(RecordOps.noteDelete(rootId: rootId, noteId: id))
    }
}
