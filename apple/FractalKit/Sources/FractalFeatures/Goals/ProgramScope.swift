import FractalAPI
import FractalDomain
import Foundation

/// The programs a goal's completion touches (utils/goalCompletionPrograms.js
/// `getProgramsAffectedByGoalCompletion`): those whose goals cover it, active ones when completing, those
/// whose dates held the completion when uncompleting.
public enum ProgramScope {
    /// collectProgramGoalIds: the program's own goals, its selected goals, and its days' goals.
    static func goalIds(_ program: JSONValue) -> [String] {
        var seen = Set<String>()
        let ids = (program["goal_ids"]?.array ?? []) + (program["selected_goals"]?.array ?? [])
            + (program["days"]?.array ?? []).flatMap { $0["goal_ids"]?.array ?? [] }
        return ids.compactMap { $0.string ?? $0["id"]?.string }.filter { seen.insert($0).inserted }
    }

    static func children(_ goals: [String: JSONValue]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for goal in goals.values {
            if let parent = goal["attributes"]?["parent_id"]?.string ?? goal["parent_id"]?.string, let id = goal["id"]?.string {
                result[parent, default: []].append(id)
            }
        }
        return result
    }

    public static func affected(by goalId: String, completing: Bool, programs: [JSONValue], goals: [String: JSONValue],
                                completedAt: String? = nil, now: Date = Date()) -> [JSONValue] {
        let tree = children(goals)
        return programs.filter { program in
            guard ProgramGoalWindow.expand(goalIds(program), children: tree).contains(goalId) else { return false }
            if completing {
                return ProgramGoalWindow.status(start: program["start_date"]?.string, end: program["end_date"]?.string, on: now) == .active
            }
            guard let completedAt else { return true }
            return ProgramGoalWindow.dayFalls(completedAt, start: program["start_date"]?.string, end: program["end_date"]?.string)
        }
    }
}
