import FractalAPI
import Foundation

/// client/src/utils/goalActivitySources.js: how Goal Details words the ways an activity reaches a goal,
/// from the `sources` the server lists on each entry (services/effective_goal_activities.py).
public enum GoalActivitySources {
    private static let childKinds: Set<String> = ["descendant", "descendant_group"]

    /// Only a link row between the activity and this goal: what saving the goal's links may send.
    public static func isDirectLink(_ activity: JSONValue) -> Bool {
        if let link = activity["has_direct_link"]?.bool { return link }
        // A picked definition (no flags yet) is a new direct link; a group member never is.
        return activity["has_direct_association"]?.bool != false
            && activity["from_linked_group"]?.bool != true
            && activity["one_off_only"]?.bool != true
    }

    private static func sources(_ activity: JSONValue, _ kinds: Set<String>) -> [JSONValue] {
        (activity["sources"]?.array ?? []).filter { kinds.contains($0["kind"]?.string ?? "") }
    }

    private static func distinctGoals(_ sources: [JSONValue]) -> [JSONValue] {
        var seen = Set<String>()
        return sources.filter { source in source["goal_id"]?.string.map { seen.insert($0).inserted } ?? false }
    }

    /// The badge on a card the goal only inherits ("↑ inherited from HSPU", "↑ via HSPU's Push group").
    public static func inheritedCaption(_ activity: JSONValue) -> String {
        if activity["inherited_from_parent"]?.bool == true && activity["inherited_from_children"]?.bool != true {
            return "↓ inherited from parent"
        }
        let childSources = sources(activity, childKinds)
        let goals = distinctGoals(childSources)
        if goals.isEmpty {
            let names = activity["inherited_source_goal_names"]?.array?.compactMap(\.string) ?? []
            if names.count > 1 { return "↑ inherited from \(names.count) child goals" }
            return names.first.map { "↑ inherited from \($0)" } ?? "↑ inherited from child"
        }
        if goals.count > 1 { return "↑ inherited from \(goals.count) child goals" }
        let goal = goals[0]
        let goalName = goal["goal_name"]?.string ?? ""
        let groupOnly = childSources.filter { $0["goal_id"] == goal["goal_id"] }.allSatisfy { $0["kind"]?.string == "descendant_group" }
        if groupOnly, let group = goal["group_name"]?.string { return "↑ via \(goalName)'s \(group) group" }
        return "↑ inherited from \(goalName)"
    }

    /// The caption on a "Logged one-off" card: on this goal ("one-off · 3 times, last Dec 12") or from the
    /// descendants it was logged on ("one-off · from HSPU").
    public static func oneOffCaption(_ activity: JSONValue, formatDate: (String) -> String = { $0 }) -> String {
        let oneOffs = sources(activity, ["one_off", "one_off_descendant"])
        if oneOffs.contains(where: { $0["kind"]?.string == "one_off" }) {
            let count = Int(activity["one_off"]?["instance_count"]?.number ?? 0)
            let times = "\(count) \(count == 1 ? "time" : "times")"
            if let last = activity["one_off"]?["last_linked_at"]?.string { return "one-off · \(times), last \(formatDate(last))" }
            return "one-off · \(times)"
        }
        let goals = distinctGoals(oneOffs)
        if goals.count > 1 { return "one-off · from \(goals.count) child goals" }
        return goals.first?["goal_name"]?.string.map { "one-off · from \($0)" } ?? "one-off · from a child goal"
    }
}
