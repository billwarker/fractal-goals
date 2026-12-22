import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// One goal's detail (components/GoalDetailModal.jsx at phone width), from the phone's copy: its header,
/// its Details tab, and its edits, queued as the web's are so they work offline.
@MainActor
@Observable
public final class GoalDetailModel {
    public enum Tab: String, CaseIterable, Sendable {
        case details = "Details", timeline = "Timeline", activities = "Activities", notes = "Notes"
    }

    public let rootId: String
    public let goalId: String
    public private(set) var goal: JSONValue?
    public private(set) var goals: [String: JSONValue] = [:]
    public private(set) var programs: [JSONValue] = []
    public private(set) var activities: [String: JSONValue] = [:]
    public private(set) var groups: [JSONValue] = []
    public var tab = Tab.details
    /// The Details tab's reads have all arrived (goals, programs, activities and groups).
    public var loaded: Bool { arrived.isSuperset(of: ["goal", "program", "activity", "activity_group"]) }
    private var arrived: Set<String> = []
    /// The goal's notes, as the Notes page's timeline draws them.
    public let notes: NotesModel
    let app: AppModel

    /// `goals`: the goals the opening page already has, so the first frame shows this goal, not placeholders,
    /// while the phone's copy is read.
    public init(app: AppModel, rootId: String, goalId: String, goals: [JSONValue] = []) {
        self.app = app
        self.rootId = rootId
        self.goalId = goalId
        notes = NotesModel(app: app, rootId: rootId)
        notes.goalScope = GoalNoteScope(goalId: goalId)
        self.goals = Self.byId(goals)
        goal = self.goals[goalId]
    }

    public var levels: GoalLevels { app.goalLevels(rootId: rootId) }

    /// The Timeline tab's reads.
    public func makeTimeline() -> GoalTimelineModel { GoalTimelineModel(app: app, rootId: rootId, goalId: goalId) }

    /// What the Details tab shows: the goal and those around it, programs, activities.
    public func observe() async {
        async let goals: Void = observeGoals()
        async let programs: Void = observePrograms()
        async let activities: Void = observeActivities()
        _ = await (goals, programs, activities)
    }

    /// The goal's notes. They read every note and the sessions, goals and activities notes mention, which
    /// is heavy on a long history, so only once something shows them (the Notes tab, a completed goal's
    /// completion note, a review opened from a link).
    public func observeNotes() async {
        await notes.observe()
    }

    private func observeActivities() async {
        async let definitions: Void = observeDefinitions()
        async let groups: Void = observeGroups()
        _ = await (definitions, groups)
    }

    private func observeDefinitions() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity", rootId: rootId) {
                activities = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                arrived.insert("activity")
            }
        } catch {}
    }

    private func observeGroups() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity_group", rootId: rootId) {
                groups = entities.map(\.data)
                arrived.insert("activity_group")
            }
        } catch {}
    }

    private func observeGoals() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("goal", rootId: rootId) {
                goals = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                arrived.insert("goal")
                goal = goals[goalId]
            }
        } catch {}
    }

    private func observePrograms() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("program", rootId: rootId) {
                programs = entities.map(\.data)
                arrived.insert("program")
            }
        } catch {}
    }

    /// The goals as a test has them, in place of the mirror's.
    package func replaceGoals(_ goals: [String: JSONValue]) {
        self.goals = goals
        goal = goals[goalId]
    }

    nonisolated static func byId(_ rows: [JSONValue]) -> [String: JSONValue] {
        Dictionary(rows.compactMap { row in row["id"]?.string.map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
    }

    nonisolated public static func field(_ goal: JSONValue?, _ key: String) -> JSONValue? {
        guard let goal else { return nil }
        let value = goal[key] ?? goal["attributes"]?[key]
        return value?.isNull == true ? nil : value
    }

    public var name: String { goal?["name"]?.string ?? "" }
    public var type: String? { goal?["type"]?.string }
    public var description: String { Self.field(goal, "description")?.string ?? "" }
    public var completed: Bool { goal?["completed"]?.bool ?? false }
    public var paused: Bool { goal?["paused"]?.bool ?? false }
    public var isSmart: Bool { SmartGoals.isSmart(goal) }
    public var deadline: String? { Self.field(goal, "deadline")?.string }
    public var childTypeName: String? { GoalTree.childTypeName(for: type) }

    /// smart_status from the server: which of S, M, A, R and T the goal meets.
    public var smart: [(letter: String, met: Bool)] {
        let status = goal?["smart_status"]
        return [("S", "specific"), ("M", "measurable"), ("A", "achievable"), ("R", "reviewed"), ("T", "timeBound")].map { letter, key in
            let met = status?[key]?.bool ?? (key == "reviewed" ? status?["relevant"]?.bool : nil) ?? false
            return (letter, met)
        }
    }

    /// The header's status: paused, else active when practice reaches it (the active lineage), else inactive.
    public func status(activeLineage: Set<String>?) -> String {
        if paused { return "paused" }
        guard let activeLineage else { return "active" }
        return activeLineage.contains(goalId) ? "active" : "inactive"
    }

    public var timeZone: TimeZone {
        app.timeZone
    }

    /// The header's dates: Created, then Completed (replacing Due once done) or Due, then Age.
    public var dates: [(label: String, value: String)] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        var rows: [(String, String)] = []
        let created = Self.field(goal, "created_at")?.string.flatMap(SessionCardContent.parseDate)
        if let created {
            formatter.dateFormat = "MMM d, yyyy"
            rows.append(("Created", formatter.string(from: created)))
        }
        if completed, let done = goal?["completed_at"]?.string.flatMap(SessionCardContent.parseDate) {
            formatter.dateFormat = "MMM d, yyyy, h:mm a"
            rows.append(("Completed", formatter.string(from: done)))
        } else if let deadline {
            // GoalHeader gets the deadline from the form as its date part and shows it as written:
            // a deadline is a calendar date, so it never shifts with the time zone.
            rows.append(("Due", NoteCardContent.literalDate(String(deadline.prefix(10)))))
        }
        if let age = GoalTiming.ageLabel(createdAt: created) {
            rows.append(("Age", age))
        }
        return rows
    }

    /// CompletionConditionSummary's headline.
    /// CompletionConditionSummary's headline: the threshold's sentence (describeCondition), or how
    /// a children or manual goal completes.
    public var completionHeadline: String {
        switch Self.field(goal, "completion_condition")?.string ?? "manual" {
        case "children": return "Completes when every child goal is complete."
        case "activity_threshold":
            let condition = Self.field(goal, "condition")
            let activity = condition?["activity_definition_id"]?.string.flatMap { activities[$0] }
            return GoalCondition.describe(condition, activity: activity)
        default: return "Completes when you mark it complete."
        }
    }

    /// The threshold's own name, shown bold before the sentence.
    public var conditionName: String? {
        (Self.field(goal, "completion_condition")?.string == "activity_threshold") ? Self.field(goal, "condition")?["name"]?.string : nil
    }

    public var tracksProgress: Bool { (Self.field(goal, "completion_condition")?.string ?? "manual") != "manual" }

    /// describeCompletionSource, once the goal is complete.
    public var completionSource: String? {
        guard completed, let source = (goal?["completion_state"] ?? goal?["attributes"]?["completion_state"])?["source"]?.string else { return nil }
        return GoalCondition.describeSource(source)
    }

    /// GET /goals/condition-progress for this goal, kept by this phone.
    public func makeConditionProgress() -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/goals/condition-progress", query: ["goal_ids": goalId])
    }

    public func progressLabel(_ progress: JSONValue?) -> String {
        GoalCondition.describeProgress(progress, condition: Self.field(goal, "condition"))
    }

    /// The goal's children, sequenced ones in step order (orderSequencedSiblings).
    public var children: [JSONValue] {
        goals.values.filter { (Self.field($0, "parent_id")?.string) == goalId && $0["deleted_at"].present == nil }
            .sorted { a, b in
                let step = { (goal: JSONValue) in Self.field(goal, "sequence_position")?.number ?? .infinity }
                let order = { (goal: JSONValue) in Self.field(goal, "sort_order")?.number ?? 0 }
                return step(a) != step(b) ? step(a) < step(b) : order(a) < order(b)
            }
    }

    /// The programs that include this goal.
    public var associatedPrograms: [JSONValue] {
        programs.filter { ($0["goal_ids"]?.array ?? []).contains { $0.string == goalId } }
    }

    /// Saves the edit form's fields; only what changed is sent (RecordOps.goalUpdate).
    public func save(name: String, description: String, deadline: String?) async throws {
        guard let goal else { return }
        let updates: [String: JSONValue] = [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "description": .string(description),
            "deadline": deadline.map(JSONValue.string) ?? .null,
        ]
        guard let draft = RecordOps.goalUpdate(rootId: rootId, goal: goal, updates: updates) else { return }
        _ = try await app.submit(draft)
    }
}
