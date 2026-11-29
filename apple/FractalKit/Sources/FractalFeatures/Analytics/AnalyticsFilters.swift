import FractalAPI
import Foundation

/// components/analytics/analyticsGlobalFilters.js: the Analytics filters (goals, activities and groups,
/// tags, session templates and program days) and a date range, and what they keep.
public struct AnalyticsFilters: Sendable, Equatable {
    public var goalIds: [String] = []
    public var includeDescendants = true
    public var includeInheritedActivities = true
    public var activityIds: [String] = []
    public var groupIds: [String] = []
    /// nil: no tag filter. "all": instances having every chosen tag; "exact": exactly the chosen set
    /// (an empty set means untagged).
    public var tagIds: [String]?
    public var tagMatch = "exact"
    public var templateIds: [String] = []
    public var programDayIds: [String] = []
    /// Inclusive "YYYY-MM-DD" days.
    public var start: String?
    public var end: String?

    public init() {}

    /// normalizeGlobalFilters, from a saved layout's filters.
    public init(_ value: JSONValue?) {
        let ids = { (list: JSONValue?) in Array(NSOrderedSet(array: (list?.array ?? []).compactMap(\.string))) as? [String] ?? [] }
        goalIds = ids(value?["goals"]?["goalIds"])
        includeDescendants = value?["goals"]?["includeDescendants"]?.bool != false
        includeInheritedActivities = value?["goals"]?["includeInheritedActivities"]?.bool != false
        activityIds = ids(value?["activities"]?["activityIds"])
        groupIds = ids(value?["activities"]?["groupIds"])
        if let tags = value?["tags"], tags.object != nil {
            tagIds = ids(tags["tagIds"])
            tagMatch = tags["match"]?.string == "all" ? "all" : "exact"
        }
        templateIds = ids(value?["sessions"]?["templateIds"])
        programDayIds = ids(value?["sessions"]?["programDayIds"])
    }

    public var json: JSONValue {
        let strings = { (list: [String]) in JSONValue.array(list.map(JSONValue.string)) }
        return [
            "goals": ["goalIds": strings(goalIds), "includeDescendants": .bool(includeDescendants),
                      "includeInheritedActivities": .bool(includeInheritedActivities)],
            "activities": ["activityIds": strings(activityIds), "groupIds": strings(groupIds)],
            "tags": tagIds.map { ["tagIds": strings($0), "match": .string(tagMatch)] } ?? .null,
            "sessions": ["templateIds": strings(templateIds), "programDayIds": strings(programDayIds)],
        ]
    }

    public var hasInstanceScope: Bool { tagIds != nil || !templateIds.isEmpty || !programDayIds.isEmpty }
    public var isActive: Bool {
        !goalIds.isEmpty || !activityIds.isEmpty || !groupIds.isEmpty || hasInstanceScope || start != nil || end != nil
    }

    /// How many filters are set, for "N active".
    public var activeCount: Int {
        [!goalIds.isEmpty, !activityIds.isEmpty || !groupIds.isEmpty, tagIds != nil, !templateIds.isEmpty, !programDayIds.isEmpty,
         start != nil || end != nil].filter { $0 }.count
    }

    /// sessionMatchesScope.
    public func keeps(session: JSONValue) -> Bool {
        if !templateIds.isEmpty && !templateIds.contains(session["template_id"]?.string ?? "") { return false }
        if !programDayIds.isEmpty && !programDayIds.contains(session["program_day_id"]?.string ?? "") { return false }
        return true
    }

    /// instanceMatchesScope.
    public func keeps(instance: JSONValue, session: JSONValue) -> Bool {
        guard keeps(session: session) else { return false }
        guard let chosen = tagIds else { return true }
        let own = Set((instance["tags"]?.array ?? []).compactMap { $0["id"]?.string })
        if tagMatch == "all" { return chosen.allSatisfy(own.contains) }
        return own.count == chosen.count && chosen.allSatisfy(own.contains)
    }

    public struct Resolved: Sendable, Equatable {
        public let goalIds: Set<String>
        /// nil: no goal or activity filter.
        public let activityIds: Set<String>?
        public let sessionIds: Set<String>
    }

    static func descendants(_ ids: [String], parents: [(id: String, parent: String?)]) -> Set<String> {
        var children: [String: [String]] = [:]
        for item in parents { children[item.parent ?? "__root__", default: []].append(item.id) }
        var collected = Set(ids)
        var stack = ids
        while let current = stack.popLast() {
            for child in children[current] ?? [] where collected.insert(child).inserted { stack.append(child) }
        }
        return collected
    }

    /// resolveAnalyticsGlobalFilters: the goals in scope, the activities they (and the activity filter)
    /// allow, and the sessions those activities were done in.
    public func resolve(goals: [JSONValue], activities: [JSONValue], groups: [JSONValue], instances: [String: [JSONValue]]) -> Resolved {
        let parent = { (goal: JSONValue) in goal["parent_id"]?.string ?? goal["attributes"]?["parent_id"]?.string }
        let goalParents = goals.compactMap { goal in goal["id"]?.string.map { ($0, parent(goal)) } }
        let groupParents = groups.compactMap { group in group["id"]?.string.map { ($0, group["parent_id"]?.string) } }
        let scopedGoals = includeDescendants ? Self.descendants(goalIds, parents: goalParents) : Set(goalIds)
        let selectedGroups = Self.descendants(groupIds, parents: groupParents)
        let goalLinks = { (item: JSONValue) in ((item["associated_goal_ids"] ?? item["goal_ids"])?.array ?? []).compactMap(\.string) }
        var allowed: Set<String>?
        if !scopedGoals.isEmpty {
            var ids = Set<String>()
            for activity in activities where goalLinks(activity).contains(where: scopedGoals.contains) {
                if let id = activity["id"]?.string { ids.insert(id) }
            }
            for group in groups where goalLinks(group).contains(where: scopedGoals.contains) {
                let under = Self.descendants([group["id"]?.string ?? ""], parents: groupParents)
                for activity in activities where under.contains(activity["group_id"]?.string ?? "") {
                    if let id = activity["id"]?.string { ids.insert(id) }
                }
            }
            if includeInheritedActivities {
                let parents = Dictionary(goalParents.map { ($0.0, $0.1) }, uniquingKeysWith: { first, _ in first })
                var ancestors = Set<String>()
                for goal in goalParents where scopedGoals.contains(goal.0) {
                    var current = goal.1
                    while let id = current, ancestors.insert(id).inserted { current = parents[id] ?? nil }
                }
                for activity in activities where goalLinks(activity).contains(where: ancestors.contains) {
                    if let id = activity["id"]?.string { ids.insert(id) }
                }
            }
            allowed = ids
        }
        if !activityIds.isEmpty || !selectedGroups.isEmpty {
            var explicit = Set(activityIds)
            for activity in activities where selectedGroups.contains(activity["group_id"]?.string ?? "") {
                if let id = activity["id"]?.string { explicit.insert(id) }
            }
            allowed = allowed.map { $0.intersection(explicit) } ?? explicit
        }
        var sessions = Set<String>()
        if let allowed {
            for (id, rows) in instances where allowed.contains(id) {
                for row in rows { if let session = row["session_id"]?.string { sessions.insert(session) } }
            }
        }
        return Resolved(goalIds: scopedGoals, activityIds: allowed, sessionIds: sessions)
    }
}
