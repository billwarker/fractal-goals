import FractalAPI
import FractalDomain
import FractalSync
import Foundation

/// GoalEditForm's values (hooks/useGoalForm.js) and what saving sends (utils/goalFormPayload.js): only
/// what changed, keeping the pairs the server reads together, so an edit never undoes another device's
/// change to a field it left alone. A new goal queues as `record.goal.create`, as the web's does.
public struct GoalFormValues: Equatable, Sendable {
    public var name = ""
    public var icon: String?
    public var description = ""
    /// "YYYY-MM-DD", or empty.
    public var startedAt = ""
    public var deadline = ""
    public var reviewsOn = true
    /// Nil follows the level's cadence.
    public var reviewCadence: GoalReview.Cadence?
    public var completionCondition = "manual"
    public var conditionDraft: GoalCondition.Draft?
    public var inheritParentActivities = false
    public var trackActivities = true

    public init() {}

    /// The form for an existing goal.
    public init(goal: JSONValue) {
        let field = { (key: String) in GoalDetailModel.field(goal, key) }
        name = goal["name"]?.string ?? ""
        icon = field("icon")?.string
        description = field("description")?.string ?? ""
        startedAt = field("started_at")?.string.map { String($0.prefix(10)) } ?? ""
        deadline = field("deadline")?.string.map { String($0.prefix(10)) } ?? ""
        reviewsOn = field("review_disabled")?.bool != true
        if let value = field("review_cadence_value")?.number, let unit = field("review_cadence_unit")?.string {
            reviewCadence = GoalReview.Cadence(value: Int(value), unit: unit)
        }
        completionCondition = field("completion_condition")?.string ?? "manual"
        conditionDraft = GoalCondition.toDraft(field("condition"))
        inheritParentActivities = field("inherit_parent_activities")?.bool ?? false
        trackActivities = field("track_activities")?.bool ?? true
    }

    /// toPayload.
    func payload(usesReviews: Bool) -> [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "name": .string(name),
            "icon": icon.map(JSONValue.string) ?? .null,
            "description": .string(description),
            "deadline": deadline.isEmpty ? .null : .string(deadline),
            "inherit_parent_activities": .bool(inheritParentActivities), "track_activities": .bool(trackActivities),
            "completion_condition": .string(completionCondition),
        ]
        if completionCondition == "activity_threshold", let draft = conditionDraft { fields["condition"] = GoalCondition.payload(draft) }
        if !startedAt.isEmpty { fields["started_at"] = .string(startedAt) }
        if usesReviews {
            fields["review_cadence_value"] = reviewCadence.map { .number(Double($0.value)) } ?? .null
            fields["review_cadence_unit"] = reviewCadence.map { .string($0.unit) } ?? .null
            fields["review_disabled"] = .bool(!reviewsOn)
        }
        return fields
    }

    /// goalFormChanges: what this edit changed against where it started, pairs kept together.
    public func changes(from start: GoalFormValues, usesReviews: Bool) -> [String: JSONValue] {
        let before = start.payload(usesReviews: usesReviews)
        let after = payload(usesReviews: usesReviews)
        var changes = after.filter { before[$0.key] != $0.value }
        for pair in [["completion_condition", "condition"], ["review_cadence_value", "review_cadence_unit"]]
        where pair.contains(where: { changes[$0] != nil }) {
            for field in pair { if let value = after[field] { changes[field] = value } }
        }
        return changes
    }

    /// The threshold editor's errors, when it's the chosen way to complete.
    public func conditionErrors(activities: [String: JSONValue]) -> [String: String] {
        guard completionCondition == "activity_threshold" else { return [:] }
        guard let draft = conditionDraft else { return ["activity": "Choose an activity in this fractal"] }
        return GoalCondition.validate(draft, activity: activities[draft.activityId])
    }
}

extension GoalDetailModel {
    /// The goal's level: whether it reviews, its cadence and due-date horizon.
    public var levelConfig: JSONValue? { goal.flatMap { levels.level(for: $0) } }
    public var usesReviews: Bool { levelConfig?["uses_reviews"]?.bool ?? false }

    /// GoalReviewCadence's "next review" line for the cadence and start date being edited.
    public func nextReviewLine(_ values: GoalFormValues) -> String? {
        let pauses = (review?["pauses"]?.array ?? []).compactMap { pause -> (String, String?)? in
            guard let on = pause["paused_on"]?.string else { return nil }
            return (on, pause["resumed_on"]?.string)
        }
        return GoalReview.describeNextReview(cadence: values.reviewCadence ?? levelCadence ?? GoalReview.Cadence(value: 1, unit: "months"),
                                             lastReviewOn: review?["last_review_on"]?.string,
                                             deferredUntil: review?["deferred_until"]?.string, pauses: pauses,
                                             startedAt: values.startedAt.isEmpty ? nil : values.startedAt,
                                             createdAt: Self.field(goal, "created_at")?.string, paused: paused, today: reviewToday)
    }
    public var levelCadence: GoalReview.Cadence? {
        guard let value = levelConfig?["review_cadence_value"]?.number, let unit = levelConfig?["review_cadence_unit"]?.string else {
            return nil
        }
        return GoalReview.Cadence(value: Int(value), unit: unit)
    }

    /// The goal's own and inherited activities, for the threshold editor's choices.
    public var associatedActivityIds: Set<String> {
        GoalActivityLinks(goals: goals, activities: activities, groups: groups).direct(goalId)
    }

    /// Soft due-date guidance (goalDeadlineRules.js), saved either way.
    public func deadlineWarnings(_ values: GoalFormValues, creatingType: String? = nil) -> [String] {
        let level = creatingType.flatMap { levels.level(named: $0) } ?? levelConfig
        let parent = creatingType != nil ? goal : Self.field(goal, "parent_id")?.string.flatMap { goals[$0] }
        let children = creatingType != nil ? [] : goals.values.filter { Self.field($0, "parent_id")?.string == goalId }
        let horizon = { (prefix: String) -> (amount: Int?, unit: String?)? in
            level.map { (Int($0["\(prefix)_value"]?.number ?? -1).nonNegative, $0["\(prefix)_unit"]?.string) }
        }
        let context = GoalDeadlineRules.Context(
            parentDeadline: Self.field(parent, "deadline")?.string,
            childDeadlines: children.map { Self.field($0, "deadline")?.string },
            startedAt: values.startedAt.isEmpty ? (creatingType != nil ? nil : Self.field(goal, "started_at")?.string ?? Self.field(goal, "created_at")?.string)
                : values.startedAt,
            horizonMin: horizon("deadline_min"), horizonMax: horizon("deadline_max"))
        return GoalDeadlineRules.warnings(for: values.deadline.isEmpty ? nil : values.deadline, context: context)
            .map { $0.describe(formatDate: NoteCardContent.literalDate) }
    }

    /// Saves the edit form: only what changed, queued (record.goal.update with `_base`).
    public func save(_ values: GoalFormValues, from start: GoalFormValues) async throws {
        guard let goal else { return }
        let changes = values.changes(from: start, usesReviews: usesReviews)
        guard !changes.isEmpty, let draft = RecordOps.goalUpdate(rootId: rootId, goal: goal, updates: changes) else { return }
        _ = try await app.submit(draft)
    }

    /// The child levels a new goal under this one may take, nearest first (getValidChildTypes).
    public var childTypes: [String] {
        let ranks = ["UltimateGoal", "LongTermGoal", "MidTermGoal", "ShortTermGoal", "ImmediateGoal"]
        guard let type, let index = ranks.firstIndex(of: type) else { return [] }
        return Array(ranks[(index + 1)...])
    }

    /// The default deadline pre-populated for a new goal at `childType`, counted from today (useLevelDefaultDeadline.js).
    public func defaultDeadline(for childType: String) -> String? {
        guard let level = levels.level(named: childType),
              let rawValue = level["default_deadline_offset_value"]?.number, Int(rawValue) > 0
        else { return nil }
        return GoalDeadlineRules.addInterval(reviewToday, amount: Int(rawValue), unit: level["default_deadline_offset_unit"]?.string ?? "days")
    }

    /// Expands directly selected activity IDs and linked group IDs (including subgroups) into all eligible activity IDs.
    public func expandedActivityIds(directIds: Set<String>, linkedGroupIds: Set<String>) -> Set<String> {
        var result = directIds
        guard !linkedGroupIds.isEmpty else { return result }
        var groupTree = linkedGroupIds
        var queue = Array(linkedGroupIds)
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for group in groups where group["parent_id"]?.string == current {
                if let id = group["id"]?.string, groupTree.insert(id).inserted { queue.append(id) }
            }
        }
        for (id, activity) in activities {
            if let groupId = activity["group_id"]?.string, groupTree.contains(groupId) {
                result.insert(id)
            }
        }
        return result
    }

    /// Same-level children of this goal, matched by canonical type (GoalCreateSequenceSection.jsx).
    public func sequenceSiblings(for childType: String) -> [JSONValue] {
        goals.values.filter { candidate in
            Self.field(candidate, "parent_id")?.string == goalId
                && Self.field(candidate, "deleted_at") == nil
                && candidate["type"]?.string == childType
        }.sorted { (Self.field($0, "sort_order")?.number ?? 0) < (Self.field($1, "sort_order")?.number ?? 0) }
    }
}

private extension Int {
    var nonNegative: Int? { self < 0 ? nil : self }
}
