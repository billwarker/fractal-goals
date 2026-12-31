import FractalAPI
import FractalDomain
import Foundation

/// What the calendar marks on a day: open goals due then, goals with a deadline completed then, and goals whose next
/// review falls then. goalsBadgedOnDate and buildGoalReviewCalendarEvents (client/src/utils/programCalendarGoalEvents.js).
public struct ProgramDayGoals: Equatable, Sendable {
    public var due: [JSONValue] = []
    public var completed: [JSONValue] = []
    public var reviews: [JSONValue] = []

    public var isEmpty: Bool { due.isEmpty && completed.isEmpty && reviews.isEmpty }

    static func on(_ date: String, goals: [JSONValue], reviewLineage: Set<String>, timeZone: TimeZone) -> ProgramDayGoals {
        var groups = ProgramDayGoals()
        for goal in goals {
            let deadline = GoalDeadlineRules.isoDate(GoalDetailModel.field(goal, "deadline")?.string)
            if GoalDetailModel.field(goal, "completed")?.bool == true {
                let completedOn = GoalDetailModel.field(goal, "completed_at")?.string.flatMap(SessionCardContent.parseDate)
                    .map { ProgramCalendarModel.dayFormatter(timeZone).string(from: $0) }
                if let deadline, (completedOn ?? deadline) == date { groups.completed.append(goal) }
            } else if deadline == date {
                groups.due.append(goal)
            }
            let review = GoalDetailModel.field(goal, "review")
            if let next = review?["next_review_on"]?.string, next.prefix(10) == date,
               ["due", "upcoming"].contains(review?["status"]?.string ?? ""),
               let id = goal["id"]?.string, reviewLineage.contains(id) {
                groups.reviews.append(goal)
            }
        }
        return groups
    }

    /// programLineageGoalIds: the program's scoped goals and every ancestor (where reviewed levels sit).
    static func lineage(of program: JSONValue?, goals: [JSONValue]) -> Set<String> {
        guard let program else { return [] }
        let byId = Dictionary(goals.compactMap { goal in goal["id"]?.string.map { ($0, goal) } }, uniquingKeysWith: { first, _ in first })
        // A synced program's `scope_goal_ids` is empty (only the web's reads fill it), so the scope is worked out here.
        let scope = ProgramGoalWindow.expand(ProgramScope.goalIds(program), children: ProgramScope.children(byId))
        var lineage = Set<String>()
        for id in scope {
            var current: String? = id
            while let next = current, lineage.insert(next).inserted {
                current = GoalDetailModel.field(byId[next], "parent_id")?.string
            }
        }
        return lineage
    }
}

extension ProgramCalendarModel {
    public func dayGoals(on date: String) -> ProgramDayGoals {
        .on(date, goals: goals, reviewLineage: ProgramDayGoals.lineage(of: displayProgram, goals: goals), timeZone: timeZone)
    }

    /// Whether the day's cell carries the deadline flag: an open goal is due then.
    public func hasGoalDue(on date: String) -> Bool {
        goals.contains { goal in
            GoalDeadlineRules.isoDate(GoalDetailModel.field(goal, "deadline")?.string) == date
                && GoalDetailModel.field(goal, "completed")?.bool != true
        }
    }
}
