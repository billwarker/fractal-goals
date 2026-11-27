import FractalAPI
import FractalDomain
import Foundation

/// The display context the server adds to notes on the Notes page (`serialize_note_display`,
/// services/note_display_context.py), worked out here from the phone's copy of the sessions, goals,
/// activities, programs and templates, so the feed reads the same offline.
public struct NoteDisplaySources: Sendable {
    public var sessions: [String: JSONValue] = [:]
    public var goals: [String: JSONValue] = [:]
    public var activities: [String: JSONValue] = [:]
    public var programs: [String: JSONValue] = [:]
    public var templates: [String: JSONValue] = [:]

    public init(sessions: [String: JSONValue] = [:], goals: [String: JSONValue] = [:], activities: [String: JSONValue] = [:],
                programs: [String: JSONValue] = [:], templates: [String: JSONValue] = [:]) {
        self.sessions = sessions
        self.goals = goals
        self.activities = activities
        self.programs = programs
        self.templates = templates
    }

    /// Ancestors named on a goal note's path, nearest last (GOAL_PATH_DEPTH).
    static let goalPathDepth = 2

    public func enrich(_ note: JSONValue) -> JSONValue {
        guard var fields = note.object else { return note }
        func set(_ key: String, _ value: String?) { if let value { fields[key] = .string(value) } }

        if let session = note["session_id"]?.string.flatMap({ sessions[$0] }) {
            let data = SessionCardContent.templateData(session)
            set("session_name", session["name"]?.string)
            set("session_date", session["session_start"]?.string ?? session["created_at"]?.string)
            let template = session["template_id"]?.string.flatMap { templates[$0] }
            let snapshot = data["template_name"]?.string?.trimmingCharacters(in: .whitespaces)
            let live = template?["name"]?.string?.trimmingCharacters(in: .whitespaces)
            set("session_template_name", [snapshot, live].compactMap { $0 }.first { !$0.isEmpty } ?? session["name"]?.string)
            let liveColor = template.map(SessionCardContent.templateData)?["template_color"]?.string
            let color = [liveColor, data["template_color"]?.string].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                .first { $0.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil }
            set("session_template_color", color)
        }

        if let goal = note["goal_id"]?.string.flatMap({ goals[$0] }), goal["deleted_at"]?.string == nil {
            set("goal_name", goal["name"]?.string)
            set("goal_type", goal["type"]?.string ?? goal["attributes"]?["type"]?.string)
            fields["goal_is_smart"] = .bool(goal["is_smart"]?.bool ?? false)
            fields["goal_completed"] = .bool(goal["completed"]?.bool ?? goal["attributes"]?["completed"]?.bool ?? false)
        }

        if let activity = note["activity_definition_id"]?.string.flatMap({ activities[$0] }) {
            set("activity_definition_name", activity["name"]?.string)
        }

        let context = note["context_type"]?.string
        if context == "program" || context == "program_date",
           let program = (note["program_id"]?.string ?? note["context_id"]?.string).flatMap({ programs[$0] }) {
            let blocks = (program["blocks"]?.array ?? []).sorted {
                ($0["start_date"]?.string ?? "", $0["id"]?.string ?? "") < ($1["start_date"]?.string ?? "", $1["id"]?.string ?? "")
            }
            set("program_name", program["name"]?.string)
            set("program_color", program["color"]?.string ?? blocks.compactMap { $0["color"]?.string }.first)
            if context == "program_date", let date = note["calendar_date"]?.string {
                let block = blocks.first { block in
                    guard let start = block["start_date"]?.string, let end = block["end_date"]?.string else { return false }
                    return String(start.prefix(10)) <= date && date <= String(end.prefix(10))
                }
                set("block_color", block?["color"]?.string)
            }
        }

        if let instanceId = note["activity_instance_id"]?.string,
           let instance = note["session_id"]?.string.flatMap({ sessions[$0] })?["activity_instances"]?.array?
            .first(where: { $0["id"]?.string == instanceId }) {
            fields["instance_completed"] = .bool(instance["completed"]?.bool ?? false)
            let sets = (instance["sets"]?.array ?? []).filter { !($0["metrics"]?.array ?? []).isEmpty }
            if let setId = note["activity_set_id"]?.string, let noted = sets.first(where: { $0["id"]?.string == setId }) {
                fields["set_metrics"] = noted["metrics"] ?? .array([])
            }
            let loose = instance["metrics"]?.array ?? []
            if !sets.isEmpty {
                fields["instance_sets"] = .array(sets.map { ["id": $0["id"] ?? .null, "metrics": $0["metrics"] ?? .array([])] })
            } else if !loose.isEmpty {
                fields["instance_metrics"] = .array(loose)
            }
            if let plan = instance["prescription"]?["notes"]?.string, !plan.isEmpty, !sets.isEmpty || !loose.isEmpty {
                fields["instance_plan_note"] = .string(plan)
            }
        }

        if context == "goal", let goalId = note["goal_id"]?.string {
            var path: [JSONValue] = []
            var current = goals[goalId].flatMap(Self.parentId)
            while let id = current, let goal = goals[id], path.count < Self.goalPathDepth {
                path.insert(.string(goal["name"]?.string ?? ""), at: 0)
                current = Self.parentId(goal)
            }
            fields["goal_path"] = .array(path)
        }
        return .object(fields)
    }

    static func parentId(_ goal: JSONValue) -> String? {
        goal["parent_id"]?.string ?? goal["attributes"]?["parent_id"]?.string
    }
}

/// components/notes/NoteTimeline.jsx in its timeline presentation: days, and within a day runs of one
/// session's notes (themselves split into runs on one activity) or notes that stand alone.
public struct NoteTimelineDay: Identifiable, Equatable, Sendable {
    public enum Row: Equatable, Sendable {
        case session(SessionGroup)
        case standalone(JSONValue)
    }

    public struct SessionGroup: Equatable, Sendable {
        public let sessionId: String
        public let name: String
        /// The template's own colour, for the node and bracket; nil leaves them muted.
        public let color: String?
        public let rootId: String?
        public let runs: [InstanceRun]
        public var count: Int { runs.reduce(0) { $0 + $1.notes.count } }
    }

    public struct InstanceRun: Equatable, Sendable {
        public let instanceId: String?
        public let notes: [JSONValue]
    }

    public let date: String
    public let rows: [Row]
    public var id: String { date }

    static func days(_ notes: [JSONValue], timeZone: TimeZone, now: Date = Date()) -> [NoteTimelineDay] {
        var days: [(String, [JSONValue])] = []
        for note in notes {
            let label = NotesModel.dateLabel(note["created_at"]?.string, timeZone: timeZone, now: now)
            if days.last?.0 == label { days[days.count - 1].1.append(note) } else { days.append((label, [note])) }
        }
        return days.map { NoteTimelineDay(date: $0.0, rows: rows($0.1)) }
    }

    /// groupNotesBySession, then groupNotesByInstance within each session.
    static func rows(_ notes: [JSONValue]) -> [Row] {
        var groups: [(sessionId: String?, notes: [JSONValue])] = []
        for note in notes {
            let sessionId = note["session_id"]?.string
            if let sessionId, groups.last?.sessionId == sessionId { groups[groups.count - 1].notes.append(note) }
            else { groups.append((sessionId, [note])) }
        }
        return groups.map { group in
            guard let sessionId = group.sessionId, let first = group.notes.first else { return .standalone(group.notes[0]) }
            var runs: [InstanceRun] = []
            for note in group.notes {
                let instanceId = note["activity_instance_id"]?.string
                if let instanceId, runs.last?.instanceId == instanceId {
                    runs[runs.count - 1] = InstanceRun(instanceId: instanceId, notes: runs[runs.count - 1].notes + [note])
                } else {
                    runs.append(InstanceRun(instanceId: instanceId, notes: [note]))
                }
            }
            return .session(SessionGroup(
                sessionId: sessionId,
                name: first["session_template_name"]?.string ?? first["session_name"]?.string ?? "Session",
                color: first["session_template_color"]?.string ?? first["template_color"]?.string,
                rootId: first["root_id"]?.string, runs: runs))
        }
    }
}

/// What NoteCard.jsx shows for one note in the feed (`showContext`, the metadata type label).
public struct NoteCardContent: Equatable, Sendable {
    public enum Heading: Equatable, Sendable {
        /// A goal note: its name (which opens the goal), "Goal Completion:" or "Goal Review:" before it.
        case goal(name: String, prefix: String?, reviewStatus: String?)
        case sessionBadge(name: String, color: String?)
        case program(name: String, color: String?, date: String?, dateColor: String?, programId: String?)
        case text(String)
        case none
    }

    public enum Badge: Equatable, Sendable {
        case text(String)
        case session(name: String, color: String?)
    }

    public let note: JSONValue
    public let type: String
    public let heading: Heading
    public let typeLabel: String?
    public let pin: String?
    public let badges: [Badge]
    public let goalPath: String?
    public let setValues: String?
    public let link: (label: String, path: String)?
    public let instanceSets: [(label: String, values: String, current: Bool)]
    public let instanceValues: String?
    public let planNote: String?
    public let review: JSONValue?
    public let canEdit: Bool
    public let canCarry: Bool
    public let carryAction: String?

    public static func == (lhs: NoteCardContent, rhs: NoteCardContent) -> Bool { lhs.note == rhs.note && lhs.heading == rhs.heading }

    /// - Parameters:
    ///   - showContext: the feed's context (badges and the context line); a goal's tab shows it only with
    ///     its children's notes.
    ///   - showTypePill: the note's kind beside its heading.
    public init(note: JSONValue, suppressSession: Bool = false, suppressActivity: Bool = false,
                showContext: Bool = true, showTypePill: Bool = true) {
        self.note = note
        let type = Self.noteType(note)
        self.type = type
        let kind = NoteCategories.kindLabels[note["note_kind"]?.string ?? ""]
            ?? (type == "goal_completion_note" ? NoteCategories.kindLabels["goal_completion"] : nil)
        let review = note["review_data"].present.flatMap { $0.object == nil ? Optional<JSONValue>.none : $0 }
        self.review = review
        let label = Self.contextLabel(note, type: type, suppressSession: suppressSession)
        let setLabel = type == "activity_set_note" ? note["set_index"]?.number.map { "Set #\(Int($0) + 1)" } : nil
        let goalType = note["goal_type"]?.string
        let programLink = note["root_id"]?.string != nil && (type == "program_note" || type == "program_date_note")
            ? Self.contextLink(note) : nil
        let opensGoal = note["goal_id"]?.string != nil && note["context_type"]?.string == "goal"

        if review != nil {
            heading = .goal(name: label, prefix: NoteCategories.kindLabels["goal_review"], reviewStatus: review?["status"]?.string)
        } else if (type == "goal_note" || type == "goal_completion_note"), goalType != nil {
            heading = .goal(name: label, prefix: type == "goal_completion_note" ? NoteCategories.kindLabels["goal_completion"] : nil,
                            reviewStatus: nil)
        } else if suppressActivity {
            heading = setLabel.map { .text($0) } ?? .none
        } else if type == "session_note", suppressSession {
            heading = .text("Session note")
        } else if type == "session_note" {
            heading = .sessionBadge(name: note["session_template_name"]?.string ?? note["session_name"]?.string ?? "Session",
                                    color: note["session_template_color"]?.string ?? note["template_color"]?.string)
        } else if let programLink {
            let date = note["context_type"]?.string == "program_date" ? note["calendar_date"]?.string.map(Self.literalDate) : nil
            heading = .program(name: note["program_name"]?.string ?? "Program", color: note["program_color"]?.string,
                               date: date, dateColor: note["block_color"]?.string, programId: programLink.path.split(separator: "/").last.map(String.init))
        } else {
            heading = .text(label)
        }

        typeLabel = showTypePill && kind == nil && !suppressSession
            ? (note["note_type_label"]?.string ?? NoteCategories.typeLabels[type] ?? "Note").replacing(/\s+Note$/.ignoresCase(), with: "")
            : nil
        pin = NotesModel.carryForwardLabel(note)

        var badges: [Badge] = []
        if showContext, type != "fractal_note" {
            if !["goal_note", "goal_completion_note", "goal_review_note"].contains(type), let goal = note["goal_name"]?.string {
                badges.append(.text(goal))
            }
            if !["activity_instance_note", "activity_definition_note", "activity_set_note"].contains(type),
               let activity = note["activity_definition_name"]?.string {
                badges.append(.text(activity))
            }
            if !suppressSession, type != "session_note", note["session_name"]?.string != nil {
                badges.append(.session(name: note["session_template_name"]?.string ?? note["session_name"]?.string ?? "",
                                       color: note["session_template_color"]?.string ?? note["template_color"]?.string))
            }
            if badges.isEmpty, note["context_type"]?.string == "root" { badges.append(.text("Fractal")) }
        }
        self.badges = badges

        // NoteContextLine, unless a review's header carries it.
        let showLine = showContext && review == nil
        let hideLink = suppressSession || opensGoal || programLink != nil
        link = showLine && !suppressActivity && !hideLink ? Self.contextLink(note) : nil
        setValues = showLine && suppressActivity ? Self.setMetrics(note["set_metrics"]?.array).nilIfEmpty : nil
        let path = (note["goal_path"]?.array ?? []).compactMap(\.string)
        goalPath = showLine && note["context_type"]?.string == "goal" && !path.isEmpty ? path.joined(separator: " › ") : nil
        let sets = note["instance_sets"]?.array ?? []
        let loose = note["instance_metrics"]?.array ?? []
        let showActivity = showLine && !suppressActivity && (!sets.isEmpty || !loose.isEmpty)
        instanceSets = showActivity ? sets.enumerated().map { index, set in
            ("Set \(index + 1)", Self.setMetrics(set["metrics"]?.array).nilIfEmpty ?? "—",
             set["id"]?.string != nil && set["id"]?.string == note["activity_set_id"]?.string)
        } : []
        instanceValues = showActivity && sets.isEmpty ? Self.setMetrics(loose) : nil
        planNote = showActivity ? note["instance_plan_note"]?.string : nil

        canEdit = review == nil
        let target = note["context_type"]?.string == "session" ? "session" : note["activity_definition_name"]?.string ?? "activity"
        canCarry = note["carry_forward"]?.string != "delivered"
            && (note["activity_definition_id"]?.string != nil || note["context_type"]?.string == "session")
        carryAction = canCarry ? (note["carry_forward"]?.string == "pending" ? "Unpin from next \(target)" : "Pin to next \(target)") : nil
    }

    /// deriveNoteType.
    public static func noteType(_ note: JSONValue) -> String {
        if let type = note["note_type"]?.string { return type }
        switch note["context_type"]?.string {
        case "root": return "fractal_note"
        case "goal": return "goal_note"
        case "session": return "session_note"
        case "program": return "program_note"
        case "program_date": return "program_date_note"
        case "activity_definition": return "activity_definition_note"
        case "activity_instance": return note["set_index"]?.number != nil ? "activity_set_note" : "activity_instance_note"
        case let context? where context.hasPrefix("circuit_"): return "\(context)_note"
        default: return "note"
        }
    }

    /// noteContextLabel.
    static func contextLabel(_ note: JSONValue, type: String, suppressSession: Bool) -> String {
        if let label = note["context_display_name"]?.string { return label }
        switch type {
        case "fractal_note": return "Fractal"
        case "goal_note", "goal_completion_note", "goal_review_note":
            return note["goal_name"]?.string ?? note["content"]?.string ?? "Goal"
        case "session_note":
            return suppressSession ? "Session note" : note["session_template_name"]?.string ?? note["session_name"]?.string ?? "Session"
        case "program_note": return note["program_name"]?.string ?? "Program"
        case "program_date_note":
            return [note["program_name"]?.string ?? "Program", note["calendar_date"]?.string.map(literalDate)]
                .compactMap { $0 }.joined(separator: " · ")
        case "activity_set_note":
            return "\(note["activity_definition_name"]?.string ?? "Activity") · Set \(Int(note["set_index"]?.number ?? 0) + 1)"
        case "activity_instance_note", "activity_definition_note": return note["activity_definition_name"]?.string ?? "Activity"
        case "circuit_run_note": return "Activity circuit"
        case "circuit_round_note": return "Circuit round"
        default: return "Note"
        }
    }

    /// noteContextLink: where the note was written, as a path in the web app.
    static func contextLink(_ note: JSONValue) -> (label: String, path: String)? {
        guard let rootId = note["root_id"]?.string else { return nil }
        if let session = note["session_id"]?.string { return ("Open session", "/\(rootId)/session/\(session)") }
        if let goal = note["goal_id"]?.string { return ("Open goal", "/\(rootId)/goals?goal=\(goal)") }
        let program = note["program_id"]?.string ?? (note["context_type"]?.string == "program" ? note["context_id"]?.string : nil)
        if let program { return ("Open program", "/\(rootId)/programs/\(program)") }
        return nil
    }

    /// formatSetMetrics: "80 kg · 5 reps", "Left 30 s".
    public static func setMetrics(_ metrics: [JSONValue]?) -> String {
        (metrics ?? []).filter { !($0["value"]?.isNull ?? true) }.map { metric in
            let value = ProgressAggregations.display(metric["value"])
            let unit = metric["unit"]?.string ?? ""
            let text = unit.isEmpty ? "\(value) \(metric["name"]?.string ?? "")".trimmingCharacters(in: .whitespaces) : "\(value) \(unit)"
            if let split = metric["split_name"]?.string, !split.isEmpty { return "\(split) \(text)" }
            return text
        }.joined(separator: " · ")
    }

    /// formatLiteralDate: a calendar date as "Nov 25, 2026", without moving it across timezones.
    public static func literalDate(_ text: String) -> String {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return text }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard (1...12).contains(parts[1]) else { return text }
        return "\(months[parts[1] - 1]) \(parts[2]), \(parts[0])"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Optional where Wrapped == JSONValue {
    /// The value unless it is missing or JSON null. (`JSONValue` takes `nil` as a literal for `.null`, so a
    /// closure returning `nil` would give `.null`, not "none".)
    public var present: JSONValue? {
        guard case .some(let value) = self, !value.isNull else { return nil }
        return value
    }
}
