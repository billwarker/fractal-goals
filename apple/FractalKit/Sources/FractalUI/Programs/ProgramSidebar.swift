import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// The calendar sidebar's Program Goals hierarchy with show-completed toggle and right-aligned due dates.
/// @web programs/ProgramSidebar
struct ProgramSidebar: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var showCompletedGoals = false

    var body: some View {
        let levels = app.goalLevels(rootId: model.rootId)
        let rows = model.programGoalRows(includeCompleted: showCompletedGoals)
        if rows.isEmpty {
            FGText("No goals associated", size: .sm, tone: .muted)
                .italic()
                .padding(.top, Metric.spacing("xs"))
        } else {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                HStack {
                    FGText("Select a goal's icon to add a goal under it.", size: .xxs, tone: .muted)
                    Spacer(minLength: Metric.spacing("sm"))
                    Toggle(isOn: $showCompletedGoals) {
                        FGText("Show completed", size: .xxs, tone: .secondary)
                    }
                    .toggleStyle(CheckboxStyle())
                    .fixedSize()
                }
                let hierarchyRows = FGGoalHierarchy<EmptyView>.rows(from: rows.map { (goal: $0.goal, depth: $0.depth) })
                FGGoalHierarchy(
                    rows: hierarchyRows,
                    levels: levels,
                    variant: .plan,
                    open: { id in
                        close()
                        path.append(.goal(rootId: model.rootId, goalId: id))
                    },
                    onGoalIconClick: { id in
                        close()
                        path.append(.goal(rootId: model.rootId, goalId: id))
                    },
                    getGoalIconActionLabel: { goal in
                        "Add goal under \(goal["name"]?.string ?? "goal")"
                    },
                    getGoalMetaLabel: { goal in
                        if let due = GoalTiming.due(deadline: goal["deadline"]?.string, today: model.today) {
                            return "Due: \(due.label)"
                        }
                        return "No deadline"
                    }
                )
            }
        }
    }
}
