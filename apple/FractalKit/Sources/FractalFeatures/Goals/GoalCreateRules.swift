import FractalAPI
import Foundation

/// The create form's rules, as the web's utils/goalCreateRules.js and GoalCreateSequenceSection.jsx have them.
public enum GoalCreateRules {
    public enum Step: Int, CaseIterable, Sendable {
        case details, activities, completion, sequence
    }

    /// createStepForField: the step a field lives on; nil for one the form doesn't show.
    public static func step(for field: String) -> Step? {
        switch field.split(separator: ".").first.map(String.init) ?? "" {
        case "name", "description", "deadline", "started_at", "type", "level_id", "parent_id": .details
        case "activity_ids", "group_ids", "activity_definition_id": .activities
        case "condition", "completion_condition": .completion
        case "sequence": .sequence
        default: nil
        }
    }

    /// createDetailsErrors: what the Details step can tell is missing before the server is asked.
    public static func detailsErrors(name: String, description: String, descriptionRequired: Bool) -> [String: String] {
        var errors: [String: String] = [:]
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors["name"] = "Goal Name is required" }
        if descriptionRequired, description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors["description"] = "This level needs a description"
        }
        return errors
    }

    /// parentCapacityMessage: a parent already holding as many goals as its level allows; nil otherwise.
    public static func capacityMessage(parentName: String, childCount: Int, limit: Int?) -> String? {
        guard let limit, childCount >= limit else { return nil }
        return limit == 0
            ? "“\(parentName)” can’t have child goals at its level."
            : "“\(parentName)” already has \(childCount) child \(childCount == 1 ? "goal" : "goals"), the most its level allows. Move, delete or raise the limit first."
    }

    /// A step of the sequence being drafted.
    public struct SequenceStep: Equatable, Sendable {
        public let id: String
        public let completed: Bool
        public var isDraft: Bool { id == DraftSequence.newGoal }

        public init(id: String, completed: Bool) {
            self.id = id
            self.completed = completed
        }
    }

    /// addDraftSequenceSibling: the new goal goes last, so the goal under way stays active: siblings join ahead
    /// of it until the user moves it. A completed one joins ahead of the first step still to do.
    public static func adding(_ sibling: SequenceStep, to steps: [SequenceStep]) -> [String] {
        let firstOpen = steps.firstIndex { !$0.completed }
        var at = steps.count
        if sibling.completed, let firstOpen { at = firstOpen } else if steps.last?.isDraft == true { at = steps.count - 1 }
        var ids = steps.map(\.id)
        ids.insert(sibling.id, at: at)
        return ids
    }

    /// stepStatus: Done, Active (the first still to do) or Waits.
    public static func status(of id: String, in steps: [SequenceStep]) -> String {
        if steps.first(where: { $0.id == id })?.completed == true { return "Done" }
        return steps.first { !$0.completed }?.id == id ? "Active" : "Waits"
    }

    /// The goal as the form has it, for its SMART badge (buildLiveSmartGoal).
    public static func draftGoal(_ values: GoalFormValues, type: String, activityIds: [String], level: JSONValue?) -> JSONValue {
        ["type": .string(type), "description": .string(values.description),
         "completion_condition": .string(values.completionCondition),
         "deadline": values.deadline.isEmpty ? .null : .string(values.deadline),
         "track_activities": .bool(values.trackActivities), "review_disabled": .bool(!values.reviewsOn),
         "associated_activity_ids": .array(activityIds.map(JSONValue.string)),
         "review_level": ["uses_reviews": level?["uses_reviews"] ?? false,
                          "review_cadence_value": level?["review_cadence_value"] ?? .null]]
    }
}

/// The sequence drafted while creating a goal: a track to join, or siblings to start one with.
public struct DraftSequence: Equatable, Sendable {
    /// Stands for the goal being created until it has an id.
    public static let newGoal = "__draft_new_goal__"
    public var trackId: String?
    public var stepIds: [String]

    public init(trackId: String? = nil, stepIds: [String]) {
        self.trackId = trackId
        self.stepIds = stepIds
    }
}

/// branchActivityScope.js: the activities and groups linked to the parent goal, for the picker's "Parent
/// activities" filter. Empty for the fractal's own goal, which everything belongs to.
public struct BranchActivityScope: Equatable, Sendable {
    public var activityIds: Set<String> = []
    public var groupIds: Set<String> = []
    public var isEmpty: Bool { activityIds.isEmpty && groupIds.isEmpty }

    public init() {}

    public init(parentId: String?, rootId: String, parent: JSONValue?, activities: [JSONValue], groups: [JSONValue],
                linkedActivityIds: Set<String>, linkedGroupIds: Set<String>) {
        guard let parentId, parentId != rootId else { return }
        let linksParent = { (row: JSONValue) in row["associated_goal_ids"]?.array?.contains { $0.string == parentId } == true }
        let byId = Dictionary(groups.compactMap { group in group["id"]?.string.map { ($0, group) } }, uniquingKeysWith: { first, _ in first })
        let onParent = (parent?["attributes"]?["associated_activity_group_ids"] ?? parent?["associated_activity_group_ids"])?.array ?? []
        // Groups linked to the parent, with everything nested in them.
        var linked = linkedGroupIds.union(onParent.compactMap(\.string)).union(groups.filter(linksParent).compactMap { $0["id"]?.string })
            .intersection(byId.keys)
        var queue = Array(linked)
        while let current = queue.popLast() {
            for group in groups where group["parent_id"]?.string == current {
                if let id = group["id"]?.string, linked.insert(id).inserted { queue.append(id) }
            }
        }
        let scoped = activities.filter { activity in
            linkedActivityIds.contains(activity["id"]?.string ?? "") || linksParent(activity)
                || activity["group_id"]?.string.map(linked.contains) == true
        }
        activityIds = Set(scoped.compactMap { $0["id"]?.string })
        // The groups above them too, so the folders browse cleanly.
        for start in linked.union(scoped.compactMap { $0["group_id"]?.string }) {
            var cursor: String? = start
            var seen = Set<String>()
            while let id = cursor, seen.insert(id).inserted, let group = byId[id] {
                groupIds.insert(id)
                cursor = group["parent_id"]?.string
            }
        }
    }
}
