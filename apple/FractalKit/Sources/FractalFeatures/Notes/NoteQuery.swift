import FractalAPI
import FractalDomain
import Foundation

/// One note filter specification (services/note_filter_spec.py): the Notes page's ad-hoc search and
/// each saved filter. A note must match every spec in force.
public struct NoteFilterSpec: Equatable, Sendable {
    public struct Condition: Equatable, Sendable {
        /// "contains" anywhere, or "equals" a whole word or phrase.
        public var op: String
        public var value: String

        public init(op: String, value: String) {
            self.op = op
            self.value = value
        }
    }

    public var text = ""
    public var conditions: [Condition] = []
    public var matchAny = false
    public var categories: [String] = []
    public var goalIds: [String] = []
    public var activityIds: [String] = []
    public var groupIds: [String] = []

    public init() {}

    /// `normalize_spec` for a saved filter's stored spec, older forms included.
    public init(stored spec: JSONValue?) {
        let strings = { (key: String) -> [String] in
            if let text = spec?[key]?.string { return text.split(separator: ",").map(String.init) }
            return (spec?[key]?.array ?? []).compactMap(\.string)
        }
        text = (spec?["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        conditions = (spec?["conditions"]?.array ?? []).compactMap { condition in
            guard let op = condition["op"]?.string, let value = condition["value"]?.string?.trimmingCharacters(in: .whitespaces),
                  !value.isEmpty else { return nil }
            return Condition(op: op, value: value)
        }
        matchAny = spec?["match"]?.string == "any"
        categories = strings("categories").filter { $0 != "general" }
        goalIds = strings("goal_ids") + (spec?["goal_id"]?.string.map { [$0] } ?? [])
        activityIds = strings("activity_definition_ids")
        groupIds = strings("activity_group_ids")
    }

    public var isEmpty: Bool {
        text.isEmpty && conditions.isEmpty && categories.isEmpty && goalIds.isEmpty && activityIds.isEmpty && groupIds.isEmpty
    }

    /// The spec as the API stores it, empty parts left out.
    public var json: JSONValue {
        var fields: [String: JSONValue] = [:]
        if !text.isEmpty { fields["text"] = .string(text) }
        if !conditions.isEmpty {
            fields["conditions"] = .array(conditions.map { ["op": .string($0.op), "value": .string($0.value)] })
            if conditions.count > 1 { fields["match"] = .string(matchAny ? "any" : "all") }
        }
        let list = { (ids: [String]) in JSONValue.array(ids.sorted().map(JSONValue.string)) }
        if !categories.isEmpty { fields["categories"] = list(categories) }
        if !goalIds.isEmpty { fields["goal_ids"] = list(goalIds) }
        if !activityIds.isEmpty { fields["activity_definition_ids"] = list(activityIds) }
        if !groupIds.isEmpty { fields["activity_group_ids"] = list(groupIds) }
        return .object(fields)
    }

    /// keyword_terms: whitespace-separated words, "quoted phrases" whole.
    public static func terms(_ text: String) -> [String] {
        text.matches(of: /"([^"]+)"|(\S+)/).compactMap { match in
            let term = String(match.1 ?? match.2 ?? "").trimmingCharacters(in: .whitespaces)
            return term.isEmpty ? nil : term
        }
    }

    /// `apply_spec` for one note; `activities` gives each activity's group.
    public func matches(_ note: JSONValue, activities: [String: JSONValue]) -> Bool {
        if !categories.isEmpty {
            let contexts = NoteCategories.categories.filter { categories.contains($0.value) }.flatMap(\.contextTypes)
            guard contexts.contains(note["context_type"]?.string ?? "") else { return false }
        }
        if !goalIds.isEmpty, !goalIds.contains(note["goal_id"]?.string ?? "") { return false }
        if !activityIds.isEmpty || !groupIds.isEmpty {
            let activity = note["activity_definition_id"]?.string
            let group = activity.flatMap { activities[$0] }?["group_id"]?.string
            guard activity.map(activityIds.contains) == true || group.map(groupIds.contains) == true else { return false }
        }
        let haystacks = [note["content"]?.string ?? ""] + (note["attachments"]?.array ?? []).compactMap { $0["name"]?.string }
        for term in Self.terms(text) where !haystacks.contains(where: { Self.contains($0, term) }) { return false }
        if !conditions.isEmpty {
            let results = conditions.map { condition in
                haystacks.contains { condition.op == "equals" ? Self.wholeWord($0, condition.value) : Self.contains($0, condition.value) }
            }
            if matchAny ? !results.contains(true) : results.contains(false) { return false }
        }
        return true
    }

    static func contains(_ text: String, _ term: String) -> Bool {
        text.range(of: term, options: [.caseInsensitive]) != nil
    }

    /// PostgreSQL's `\m…\M`: the value starts and ends at word boundaries.
    static func wholeWord(_ text: String, _ value: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: value)
        let pattern = "(?<![\\p{L}\\p{N}_])" + escaped + "(?![\\p{L}\\p{N}_])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// The Notes page's query (hooks/useNotesPageFilters.js) over the phone's copy, as services/note_feed.py
/// runs it: the ad-hoc spec and every saved filter chosen, then the heatmap's day.
public struct NoteQuery: Equatable, Sendable {
    public var text = ""
    public var categories: [String] = []
    public var goalIds: [String] = []
    public var activityIds: [String] = []
    public var savedFilterIds: [String] = []
    public var day: String?

    public init() {}

    /// What a saved filter made from the pane captures.
    public var spec: NoteFilterSpec {
        var spec = NoteFilterSpec()
        spec.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        spec.categories = categories
        spec.goalIds = goalIds
        spec.activityIds = activityIds
        return spec
    }

    public var hasActiveFilters: Bool { !spec.isEmpty || !savedFilterIds.isEmpty || day != nil }

    func specs(saved: [JSONValue]) -> [NoteFilterSpec] {
        [spec] + saved.filter { savedFilterIds.contains($0["id"]?.string ?? "") }.map { NoteFilterSpec(stored: $0["spec"]) }
    }

    /// The notes shown, newest first.
    public func apply(_ notes: [JSONValue], saved: [JSONValue], activities: [String: JSONValue], timeZone: TimeZone) -> [JSONValue] {
        let specs = specs(saved: saved)
        return notes.filter { note in
            guard specs.allSatisfy({ $0.matches(note, activities: activities) }) else { return false }
            guard let day else { return true }
            return note["created_at"]?.string.flatMap(SessionCardContent.parseDate).map { SessionQuery.localDay($0, in: timeZone) } == day
        }
    }

    /// `notes_heatmap`: matching notes per local day from the first to today, newest first; the chosen
    /// day aside.
    public func heatmap(_ notes: [JSONValue], saved: [JSONValue], activities: [String: JSONValue], timeZone: TimeZone,
                        now: Date = Date()) -> SessionQuery.Heatmap {
        var unfiltered = self
        unfiltered.day = nil
        var counts: [String: Int] = [:]
        for note in unfiltered.apply(notes, saved: saved, activities: activities, timeZone: timeZone) {
            guard let date = note["created_at"]?.string.flatMap(SessionCardContent.parseDate) else { continue }
            counts[SessionQuery.localDay(date, in: timeZone), default: 0] += 1
        }
        let today = SessionQuery.today(in: timeZone, now: now)
        let start = counts.keys.min() ?? today
        let end = max(today, counts.keys.max() ?? today)
        var days: [SessionQuery.Heatmap.Day] = []
        var current = end
        while current >= start {
            days.append(.init(date: current, count: counts[current] ?? 0, value: Double(counts[current] ?? 0)))
            current = SessionQuery.addDays(current, -1)
        }
        return SessionQuery.Heatmap(rangeStart: start, rangeEnd: end, byDuration: false, days: days)
    }
}
