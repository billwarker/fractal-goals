import FractalAPI
import FractalDomain
import FractalSync
import Foundation

/// The goal panel's actions beyond Edit (GoalDetailModal.jsx, GoalOptionsView.jsx): completing and
/// uncompleting, pausing, copying, moving, converting, sequencing and deleting. Each is a direct request
/// on the web too, so each needs a connection; a completion note queues as notes always do.
extension GoalDetailModel {
    /// The footer's completion button: "Mark Complete", "Mark Incomplete", or "Paused" (disabled).
    public var completionLabel: String { paused ? "Paused" : completed ? "Mark Incomplete" : "Mark Complete" }

    /// "+ Add …" shows for open goals that can have children (not Immediate Goals).
    public var canAddChild: Bool { childTypeName != nil && type != "ImmediateGoal" && !completed }

    /// GoalCompletionModal's "How this goal completes:".
    public var completionMethod: String {
        switch Self.field(goal, "completion_condition")?.string ?? "manual" {
        case "children": "When every child goal is complete"
        case "activity_threshold": Self.field(goal, "condition")?["name"]?.string ?? "When its activity threshold is met"
        default: "Manually"
        }
    }

    public var completesOnItsOwn: Bool { (Self.field(goal, "completion_condition")?.string ?? "manual") != "manual" }

    /// The programs that will log (or drop) this goal's completion.
    public func programsAffected(completing: Bool) -> [JSONValue] {
        ProgramScope.affected(by: goalId, completing: completing, programs: programs, goals: goals,
                              completedAt: goal?["completed_at"]?.string)
    }

    /// The goal's completion note, if it was given one.
    public var completionNote: JSONValue? {
        notes.allNotes.first { $0["goal_id"]?.string == goalId && $0["note_kind"]?.string == "goal_completion" }
    }

    /// GET /goals/{id}/sequence: its track's steps, the step completing it would begin, the one it began.
    public func loadSequence() async -> JSONValue? {
        guard goal.flatMap({ Self.field($0, "sequence_track_id") })?.string != nil, let api = app.account?.api else { return nil }
        return try? await api.get("\(rootId)/goals/\(goalId)/sequence", as: JSONValue.self)
    }

    /// Completes the goal: its note first (queued), then PATCH …/complete.
    public func complete(note: String, beginNext: Bool?) async throws {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            _ = try await app.submit(RecordOps.noteCreate(rootId: rootId, fields: [
                "content": .string(text), "context_type": "goal", "context_id": .string(goalId), "goal_id": .string(goalId),
                "note_kind": "goal_completion",
            ]))
        }
        var body: [String: JSONValue] = ["completed": true]
        if beginNext == false { body["begin_next"] = false }
        try await OnlineAction.send(app, "PATCH", "\(rootId)/goals/\(goalId)/complete", body: .object(body))
    }

    /// Uncompletes it, deleting its completion notes as the web does.
    public func uncomplete(pauseNext: Bool?) async throws {
        var body: [String: JSONValue] = ["completed": false]
        if pauseNext == false { body["pause_next"] = false }
        try await OnlineAction.send(app, "PATCH", "\(rootId)/goals/\(goalId)/complete", body: .object(body))
        for note in notes.allNotes where note["goal_id"]?.string == goalId && note["note_kind"]?.string == "goal_completion" {
            if let id = note["id"]?.string { _ = try? await app.submit(RecordOps.noteDelete(rootId: rootId, noteId: id)) }
        }
    }

    public func setPaused(_ paused: Bool) async throws {
        try await OnlineAction.send(app, "PATCH", "\(rootId)/goals/\(goalId)/pause", body: ["paused": .bool(paused)])
    }

    /// POST …/copy; the copy's id, to open it.
    public func copy() async throws -> String? {
        try await OnlineAction.send(app, "POST", "\(rootId)/goals/\(goalId)/copy")?["id"]?.string
    }

    public func eligibleParents(search: String) async throws -> [JSONValue] {
        guard let api = app.account?.api else { throw OnlineAction.Failure(message: OnlineAction.offlineMessage, offline: true) }
        let answer = try await api.get("\(rootId)/goals/\(goalId)/eligible-parents",
                                       query: search.isEmpty ? [:] : ["search": search], as: JSONValue.self)
        return answer.array ?? answer["goals"]?.array ?? answer["eligible_parents"]?.array ?? []
    }

    public func move(to parentId: String) async throws {
        try await OnlineAction.send(app, "PATCH", "\(rootId)/goals/\(goalId)/move", body: ["new_parent_id": .string(parentId)])
    }

    /// GoalOptionsView's convertState: levels strictly below the root's and the parent's, strictly above
    /// every child's; Immediate Goals don't convert.
    public var convertibleLevels: (convertible: Bool, levels: [JSONValue]) {
        let all = levels.levels.filter { $0["rank"]?.number != nil }
        let rank = { (goal: JSONValue?) -> Double? in goal.flatMap { self.levels.level(for: $0)?["rank"]?.number } }
        let current = goal.flatMap { levels.level(for: $0) }
        let convertible = type != "ImmediateGoal"
        guard convertible else { return (false, []) }
        let parentRank = rank(Self.field(goal, "parent_id")?.string.flatMap { goals[$0] })
        let rootRank = rank(goals[rootId])
        let childRanks = goals.values.filter { Self.field($0, "parent_id")?.string == goalId }.compactMap { rank($0) }
        let eligible = all.filter { level in
            guard let value = level["rank"]?.number, level["id"]?.string != current?["id"]?.string else { return false }
            if let rootRank, value <= rootRank { return false }
            if let parentRank, value <= parentRank { return false }
            if let maxChild = childRanks.max(), value >= maxChild { return false }
            return true
        }.sorted { ($0["rank"]?.number ?? 0) < ($1["rank"]?.number ?? 0) }
        return (true, eligible)
    }

    public func convert(to levelId: String) async throws {
        try await OnlineAction.send(app, "PATCH", "\(rootId)/goals/\(goalId)/convert-level", body: ["level_id": .string(levelId)])
    }

    /// The goal's same-level siblings (itself included), for Options → Sequence. Matched by canonical type, as the
    /// server does: a customised level has another id but is the same level.
    public var sequenceCandidates: [JSONValue] {
        let parent = Self.field(goal, "parent_id")?.string
        return goals.values.filter { candidate in
            candidate["id"]?.string == goalId
                || (Self.field(candidate, "parent_id")?.string == parent && Self.field(candidate, "deleted_at") == nil
                    && candidate["type"]?.string == type)
        }.sorted { (Self.field($0, "sort_order")?.number ?? 0) < (Self.field($1, "sort_order")?.number ?? 0) }
    }

    public func createSequence(_ goalIds: [String]) async throws {
        guard let parent = Self.field(goal, "parent_id")?.string else { return }
        try await OnlineAction.send(app, "POST", "\(rootId)/sequence-tracks",
                                    body: ["parent_goal_id": .string(parent), "goal_ids": .array(goalIds.map(JSONValue.string))])
    }

    public func setSequence(track: String, _ goalIds: [String]) async throws {
        try await OnlineAction.send(app, "PUT", "\(rootId)/sequence-tracks/\(track)", body: ["goal_ids": .array(goalIds.map(JSONValue.string))])
    }

    public func breakSequence(track: String) async throws {
        try await OnlineAction.send(app, "DELETE", "\(rootId)/sequence-tracks/\(track)")
    }
}

// MARK: Reviews (GoalReviewSection, useGoalReviewActions): direct requests on the web too.

extension GoalDetailModel {
    public var review: JSONValue? { (goal?["review"].present ?? goal?["attributes"]?["review"].present) }
    public var reviewsOff: Bool { review?["status"]?.string == "off" }

    public var reviewToday: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// isReviewDue: its next review date has come.
    public var reviewDue: Bool { GoalReview.isDue(nextReviewOn: review?["next_review_on"]?.string, today: reviewToday) }

    /// The day the goal was last reviewed, in the user's timezone; on every level, unlike `review`.
    var lastReviewedOn: String? {
        Self.field(goal, "last_reviewed_at")?.string.flatMap(SessionCardContent.parseDate)
            .map { ProgramCalendarModel.dayFormatter(timeZone).string(from: $0) }
    }

    /// goalMissedDeadline: past its deadline with no review since.
    public var deadlineMissed: Bool {
        GoalReview.isDeadlineMissed(deadline: deadline, completed: completed, paused: paused, lastReviewedOn: lastReviewedOn,
                                    today: reviewToday)
    }

    /// describeMissedDeadline: "Due Dec 19 (4 days overdue)", or nil when it isn't missed.
    public var missedDeadline: String? {
        deadlineMissed ? GoalTiming.due(deadline: deadline, today: reviewToday)?.description : nil
    }

    /// The soft guidance for a date the deadline could move to.
    public func deadlineWarnings(movingTo day: String) -> [String] {
        guard let goal else { return [] }
        var values = GoalFormValues(goal: goal)
        values.deadline = day
        return deadlineWarnings(values)
    }

    public var reviewCadence: String {
        guard let value = review?["cadence"]?["value"]?.number, let unit = review?["cadence"]?["unit"]?.string else { return "" }
        return GoalReview.describe(GoalReview.Cadence(value: Int(value), unit: unit))
    }

    /// Saves a review; the server writes the note's text from the answers and restarts the cadence. A missed deadline
    /// moves first when given a new date: saving a date twice is harmless, so a retry never repeats the note.
    public func writeReview(status: String?, answers: [String: String], deadline: String? = nil) async throws {
        if let deadline {
            _ = try await OnlineAction.send(app, "PUT", "\(rootId)/goals/\(goalId)", body: ["deadline": .string(deadline)])
        }
        var data: [String: JSONValue] = ["schema": 1, "status": status.map(JSONValue.string) ?? .null]
        for (key, value) in answers { data[key] = .string(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/notes",
                                        body: ["review_data": .object(data), "context_type": "goal", "context_id": .string(goalId),
                                               "goal_id": .string(goalId), "note_kind": "goal_review"])
    }

    /// Updates a past review note's status and answers.
    public func updateReview(noteId: String, status: String?, answers: [String: String]) async throws {
        var data: [String: JSONValue] = ["schema": 1, "status": status.map(JSONValue.string) ?? .null]
        for (key, value) in answers { data[key] = .string(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/notes/\(noteId)",
                                        body: ["review_data": .object(data)])
        await app.syncNow()
    }

    public func setReviewsOn(_ on: Bool) async throws {
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/goals/\(goalId)", body: ["review_disabled": .bool(!on)])
    }
}

// MARK: Charts (GoalChartsCarousel, useGoalCharts): attaching is a direct request on the web too.

extension GoalDetailModel {
    /// GET /goals/{id}/charts: the attached saved views and the default threshold chart.
    public func makeCharts() -> CachedRead { CachedRead(app: app, path: "\(rootId)/goals/\(goalId)/charts") }

    /// GET /goals/{id}/condition/evidence: the sessions that count toward the threshold in its active period.
    public func makeConditionEvidence() -> CachedRead { CachedRead(app: app, path: "\(rootId)/goals/\(goalId)/condition/evidence") }

    /// GET /{root}/goals/conditions?activity_id=: the goals on an activity, marked on its charts (GoalMarkers).
    public func makeGoalConditions(activityId: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/goals/conditions", query: ["activity_id": activityId])
    }

    /// GET /roots/{root}/dashboards: the saved views that could be added.
    public func makeAnalyticsViews() -> CachedRead { CachedRead(app: app, path: "roots/\(rootId)/dashboards") }

    /// buildGoalChartItems: the attached views, then the threshold chart when the goal has one.
    public func chartItems(_ payload: JSONValue?) -> [(key: String, name: String, dashboardId: String?, layout: JSONValue?)] {
        var items: [(key: String, name: String, dashboardId: String?, layout: JSONValue?)] = (payload?["charts"]?.array ?? []).map {
            ("view:\($0["dashboard_id"]?.string ?? "")", $0["name"]?.string ?? "Chart", $0["dashboard_id"]?.string, $0["layout"])
        }
        if payload?["default_chart"]?.string == "condition_progress" {
            let name = conditionName ?? GoalCondition.describe(Self.field(goal, "condition"))
            items.append(("condition_progress", Self.field(goal, "condition") == nil ? "Progress toward the goal" : "Progress toward \(name)", nil, nil))
        }
        return items
    }

    /// viewAttachProblem: only single-chart views of activities, goals or sessions can go on a goal.
    nonisolated public static func attachProblem(_ view: JSONValue) -> String? {
        if (view["kind"]?.string ?? "dashboard") != "view" { return "Only single-chart views can be added to goals" }
        let window: JSONValue? = SavedViewChart.window(view["layout"])
        if window?["selectedVisualization"].present == nil { return "This view has no chart yet" }
        if !["activities", "goals", "sessions"].contains(window?["selectedCategory"]?.string ?? "") { return "Query views stay in Analytics" }
        return nil
    }

    public func attachChart(_ dashboardId: String) async throws {
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/goals/\(goalId)/charts", body: ["dashboard_id": .string(dashboardId)])
    }

    public func detachChart(_ dashboardId: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/goals/\(goalId)/charts/\(dashboardId)")
    }
}
