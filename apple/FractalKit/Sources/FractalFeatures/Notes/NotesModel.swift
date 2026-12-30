import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The Notes page's timeline with no filters (pages/Notes.jsx, components/notes/NoteTimeline.jsx): newest
/// first, 25 at a time, grouped by day in the user's timezone, with the display context the server adds
/// worked out from the phone's copy. Edits and deletes queue as the web's do, so they work offline.
@MainActor
@Observable
public final class NotesModel {
    public struct Group: Identifiable, Equatable {
        public let date: String
        public let notes: [JSONValue]
        public var id: String { date }
    }

    public let rootId: String
    public private(set) var days: [NoteTimelineDay] = []
    public private(set) var total = 0
    public private(set) var loaded = false
    /// useNotesPageQuery's PAGE_SIZE: Load more adds a page.
    public private(set) var shown = NotesModel.pageSize
    public static let pageSize = 25
    /// The filter sheet's query; changing it starts again from the first page.
    public var query = NoteQuery() {
        didSet {
            guard query != oldValue else { return }
            if goalScope == nil { Self.savedQueries[rootId] = query }
            shown = Self.pageSize
            rebuild()
        }
    }
    private static var savedQueries: [String: NoteQuery] = [:]

    /// Looks up a loaded note by id (for opening a past review natively).
    public func note(id: String) -> JSONValue? {
        notes.first { $0["id"]?.string == id }
    }
    /// Set for a goal's Notes tab: only that goal's notes show (GoalNotesView), not the page's query.
    public var goalScope: GoalNoteScope? {
        didSet { if goalScope != oldValue { rebuild() } }
    }
    /// What a note card shows here: everything on the Notes page; on a goal's tab no kind, and context
    /// only with the children's notes (GoalNotesView).
    public func card(_ note: JSONValue, suppressSession: Bool = false, suppressActivity: Bool = false) -> NoteCardContent {
        NoteCardContent(note: note, suppressSession: suppressSession, suppressActivity: suppressActivity,
                        showContext: goalScope.map(\.includeDescendants) ?? true, showTypePill: goalScope == nil)
    }

    /// GoalNotesView's composer: a note on the goal, queued so it works offline.
    public func addGoalNote(_ content: String, attachments: [JSONValue] = []) async throws {
        guard let goalId = goalScope?.goalId else { return }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        var fields: [String: JSONValue] = [
            "content": .string(text), "context_type": "goal", "context_id": .string(goalId), "goal_id": .string(goalId),
        ]
        if !attachments.isEmpty { fields["attachments"] = .array(attachments) }
        _ = try await app.submit(RecordOps.noteCreate(rootId: rootId, fields: fields))
    }

    /// The fractal's saved filters (GET /:rootId/note-filters), kept for offline.
    public private(set) var savedFilters: [JSONValue] = []
    public private(set) var heatmap: SessionQuery.Heatmap?
    public private(set) var groups: [JSONValue] = []
    let app: AppModel
    private var notes: [JSONValue] = []
    private var sources = NoteDisplaySources()
    /// Every session as its summary (its name, date and template), and whole only the sessions that
    /// activity notes point into (for the activity's sets): never every session with its activities.
    private var sessionSummaries: [String: JSONValue] = [:]
    private var wholeSessions: [String: JSONValue] = [:]
    private var wholeSessionIds: Set<String> = []
    private var wholeSessionsTask: Task<Void, Never>?

    public init(app: AppModel, rootId: String, restoreQuery: Bool = true) {
        self.app = app
        self.rootId = rootId
        if restoreQuery, let saved = Self.savedQueries[rootId] { query = saved }
    }

    public var hasMore: Bool { total > shown }

    /// Every note of the fractal as the phone holds it, newest first.
    public var allNotes: [JSONValue] { notes }

    public func loadMore() {
        shown += Self.pageSize
        rebuild()
    }

    var timeZone: TimeZone {
        app.timeZone
    }

    public func observe() async {
        async let notes: Void = observeNotes()
        async let sessions: Void = observeSessionSummaries()
        async let goals: Void = observeSource("goal") { $0.goals = $1 }
        async let activities: Void = observeSource("activity") { $0.activities = $1 }
        async let programs: Void = observeSource("program") { $0.programs = $1 }
        async let templates: Void = observeSource("template") { $0.templates = $1 }
        async let groups: Void = observeGroups()
        async let saved: Void = loadSavedFilters()
        _ = await (notes, sessions, goals, activities, programs, templates, groups, saved)
    }

    private func observeGroups() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity_group", rootId: rootId) { groups = entities.map(\.data) }
        } catch {}
    }

    public var activities: [String: JSONValue] { sources.activities }
    public var goals: [String: JSONValue] { sources.goals }

    /// The goals the goal filter offers, in tree order with their depth.
    public var goalOptions: [(goal: JSONValue, depth: Int)] {
        guard !sources.goals.isEmpty else { return [] }
        return GoalTree(rootId: rootId, goals: Array(sources.goals.values), levels: app.goalLevels(rootId: rootId))
            .nodes.map { ($0.goal, $0.depth) }
    }

    private var savedKey: String { "note_filters:\(rootId)" }

    /// The saved filters from the server, else the last list this phone kept.
    public func loadSavedFilters() async {
        if savedFilters.isEmpty, let cached = try? app.account?.mirror.cached(savedKey)?.array { savedFilters = cached }
        guard let api = app.account?.api,
              let list = try? await api.get("\(rootId)/note-filters", as: JSONValue.self).array else { return }
        savedFilters = list
        try? app.account?.mirror.cache(savedKey, .array(list))
        // A chosen filter deleted elsewhere no longer applies.
        let ids = Set(list.compactMap { $0["id"]?.string })
        query.savedFilterIds = query.savedFilterIds.filter(ids.contains)
        rebuild()
    }

    private func send(_ method: String, _ path: String, _ body: JSONValue?) async throws -> JSONValue? {
        guard let api = app.account?.api else { return nil }
        let data = try body.map { try JSONEncoder().encode($0) }
        let response = try await api.request(method, path, body: data, headers: data == nil ? [:] : ["Content-Type": "application/json"])
        return try? JSONDecoder().decode(JSONValue.self, from: response.data)
    }

    /// A new saved filter takes over the conditions it was made from, and is chosen.
    public func createFilter(name: String, spec: NoteFilterSpec) async throws {
        let created = try await send("POST", "\(rootId)/note-filters", ["name": .string(name), "spec": spec.json])
        await loadSavedFilters()
        if let id = created?["id"]?.string {
            var next = query
            next.text = ""
            next.categories = []
            next.goalIds = []
            next.activityIds = []
            next.savedFilterIds.append(id)
            query = next
        }
    }

    public func updateFilter(_ filter: JSONValue, name: String, spec: NoteFilterSpec) async throws {
        guard let id = filter["id"]?.string else { return }
        _ = try await send("PUT", "\(rootId)/note-filters/\(id)", ["name": .string(name), "spec": spec.json])
        await loadSavedFilters()
    }

    public func deleteFilter(_ filter: JSONValue) async throws {
        guard let id = filter["id"]?.string else { return }
        _ = try await send("DELETE", "\(rootId)/note-filters/\(id)", nil)
        query.savedFilterIds.removeAll { $0 == id }
        await loadSavedFilters()
    }

    public var today: String { SessionQuery.today(in: timeZone) }

    private func observeNotes() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("note", rootId: rootId) {
                notes = entities.map(\.data).sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
                loaded = true
                followWholeSessions()
                rebuildSoon()
            }
        } catch {}
    }

    private func observeSessionSummaries() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(.init("session", rootId: rootId, summaries: true)) {
                sessionSummaries = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                mergeSessions()
            }
        } catch {}
    }

    /// Reads whole the sessions activity notes point into, again when that set changes.
    private func followWholeSessions() {
        let ids = Set(notes.compactMap { note in note["activity_instance_id"].present == nil ? nil : note["session_id"]?.string })
        guard ids != wholeSessionIds else { return }
        wholeSessionIds = ids
        wholeSessionsTask?.cancel()
        guard !ids.isEmpty, let mirror = app.account?.mirror else {
            wholeSessions = [:]
            mergeSessions()
            return
        }
        wholeSessionsTask = Task { [weak self, rootId] in
            do {
                for try await entities in mirror.observe(.init("session", rootId: rootId, ids: ids)) {
                    guard let self else { return }
                    wholeSessions = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                    mergeSessions()
                }
            } catch {}
        }
    }

    private func mergeSessions() {
        sources.sessions = sessionSummaries.merging(wholeSessions) { _, whole in whole }
        rebuildSoon()
    }

    private func observeSource(_ type: String, _ assign: (inout NoteDisplaySources, [String: JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(type, rootId: rootId) {
                assign(&sources, Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first }))
                rebuildSoon()
            }
        } catch {}
    }

    /// Reads landing together (seven on opening) rebuild the timeline once, not once each.
    private var rebuildPending = false

    private func rebuildSoon() {
        guard !rebuildPending else { return }
        rebuildPending = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            rebuildPending = false
            rebuild()
        }
    }

    private func rebuild() {
        let matching = goalScope.map { $0.filter(notes, sources: sources, groups: groups) }
            ?? query.apply(notes, saved: savedFilters, activities: sources.activities, timeZone: timeZone)
        total = matching.count
        let page = matching.prefix(shown).map(sources.enrich)
        days = NoteTimelineDay.days(Array(page), timeZone: timeZone)
        heatmap = query.heatmap(notes, saved: savedFilters, activities: sources.activities, timeZone: timeZone)
    }

    nonisolated static func group(_ notes: [JSONValue], timeZone: TimeZone, now: Date = Date()) -> [Group] {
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
    nonisolated static func dateLabel(_ iso: String?, timeZone: TimeZone, now: Date) -> String {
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
    nonisolated public static func carryForwardLabel(_ note: JSONValue) -> String? {
        let target = note["context_type"]?.string == "session" ? "session" : note["activity_definition_name"]?.string ?? "activity"
        switch note["carry_forward"]?.string {
        case "pending": return "Pinned to next \(target)"
        case "delivered": return "Carried to next \(target)"
        default: return nil
        }
    }

    public func time(_ note: JSONValue) -> String {
        guard let date = note["created_at"]?.string.flatMap(SessionCardContent.parseDate) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    public func save(_ note: JSONValue, content: String) async throws {
        guard let draft = RecordOps.noteUpdate(rootId: rootId, note: note, content: content) else { return }
        try await app.submit(draft)
    }

    /// Pins the note to the next session or instance of its activity, or unpins it: online, as the web's
    /// mutation is.
    public func setCarryForward(_ note: JSONValue, on: Bool) async throws {
        guard let id = note["id"]?.string, let api = app.account?.api else { return }
        _ = try await api.request("PUT", "\(rootId)/notes/\(id)", body: try JSONEncoder().encode(["carry_forward": on]),
                                  headers: ["Content-Type": "application/json"])
        await app.syncNow()
    }

    public func delete(_ note: JSONValue) async throws {
        guard let id = note["id"]?.string else { return }
        try await app.submit(RecordOps.noteDelete(rootId: rootId, noteId: id))
    }
}

/// GoalNotesView's choice of notes (services/goal_note_read_model.py `filter_goal_notes`): the goal's own
/// notes, notes on its activities since the linking goal was created, and notes on activity instances
/// linked to it by hand; with its children's too.
public struct GoalNoteScope: Equatable, Sendable {
    public var goalId: String
    public var includeGoalNotes = true
    public var includeActivityNotes = true
    public var includeDescendants = false

    public init(goalId: String) { self.goalId = goalId }

    func filter(_ notes: [JSONValue], sources: NoteDisplaySources, groups: [JSONValue]) -> [JSONValue] {
        let links = GoalActivityLinks(goals: sources.goals, activities: sources.activities, groups: groups)
        let goalIds = includeDescendants ? links.subtree(goalId) : [goalId]
        let starts = links.activityStarts(of: goalIds)
        let instances = sources.sessions.values.flatMap { $0["activity_instances"]?.array ?? [] }
        let instanceById = Dictionary(instances.compactMap { instance in instance["id"]?.string.map { ($0, instance) } },
                                      uniquingKeysWith: { first, _ in first })
        return notes.filter { note in
            switch note["context_type"]?.string {
            case "goal":
                return includeGoalNotes && goalIds.contains(note["goal_id"]?.string ?? "")
            case "activity_instance":
                guard includeActivityNotes else { return false }
                if goalIds.contains(note["goal_id"]?.string ?? "") { return true }
                guard let instance = note["activity_instance_id"]?.string.flatMap({ instanceById[$0] }) else { return false }
                if let start = starts[instance["activity_definition_id"]?.string ?? ""],
                   (note["created_at"]?.string.flatMap(SessionCardContent.parseDate) ?? .distantFuture) >= start { return true }
                return (instance["associated_goal_ids"]?.array ?? []).contains { goalIds.contains($0.string ?? "") }
            default:
                return false
            }
        }
    }
}
