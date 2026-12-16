import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// @web sessionDetail/ActivityAssociationModal
/// Modal for associating an activity definition with goals from the session's goal hierarchy,
/// enforcing the completion-condition unlink guard (`completesOnActivity`).
struct ActivityAssociationSheet: View {
    let model: SessionDetailModel
    let definition: JSONValue
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @State private var errorMessage: String?

    private static let eligibleTypes: Set<String> = [
        "UltimateGoal", "LongTermGoal", "MidTermGoal", "ShortTermGoal", "ImmediateGoal",
    ]

    private var definitionId: String { definition["id"]?.string ?? "" }
    private var activityName: String { definition["name"]?.string ?? "Activity" }

    private var initialGoalIds: [String] {
        (model.goalsView?["activity_goal_ids_by_activity"]?[definitionId]?.array ?? definition["associated_goal_ids"]?.array ?? [])
            .compactMap(\.string)
    }

    private var eligibleOptions: [(goal: JSONValue, depth: Int)] {
        GoalTree(rootId: model.rootId, goals: Array(model.goals.values), levels: model.levels).nodes.compactMap { node in
            guard let type = node.goal["type"]?.string, Self.eligibleTypes.contains(type) else { return nil }
            return (node.goal, node.depth)
        }
    }

    private func blockedUnlinks(for draftIds: Set<String>) -> [String] {
        let initial = Set(initialGoalIds)
        return eligibleOptions.compactMap { entry in
            let goal = entry.goal
            guard let id = goal["id"]?.string, initial.contains(id), !draftIds.contains(id) else { return nil }
            let condition = goal["attributes"]?["completion_condition"] ?? goal["completion_condition"]
            let mode = condition?["type"]?.string ?? goal["completion_mode"]?.string
            let targetActivityId = condition?["activity_definition_id"]?.string
            guard mode == "activity_threshold", targetActivityId == definitionId else { return nil }
            return goal["name"]?.string ?? "Goal"
        }
    }

    var body: some View {
        FGGoalPickerModal(
            variant: .associate,
            title: "Associate \"\(activityName)\"",
            options: eligibleOptions,
            levels: model.levels,
            initial: initialGoalIds,
            searchPlaceholder: "Search goals...",
            emptyState: "No goals available.",
            showAncestorControls: false,
            showClear: false,
            confirmLabel: "Save Associations",
            footerHint: errorMessage,
            apply: { chosen in
                let blocked = blockedUnlinks(for: Set(chosen))
                if !blocked.isEmpty {
                    errorMessage = "Change how these goals complete before unlinking: \(blocked.joined(separator: ", "))"
                    return
                }
                errorMessage = nil
                run {
                    try await model.setActivityGoals(definitionId: definitionId, goalIds: chosen)
                }
            },
            close: close
        )
    }
}
