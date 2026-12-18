import FractalAPI
import Foundation
import Observation

/// A goal's Activities tab (ActivityAssociator.jsx): the activities it tracks, directly, through a linked
/// group, or inherited from its children or parent, by group; and the changes to them, which are direct
/// requests on the web too, so they need a connection.
@MainActor
@Observable
public final class GoalActivitiesModel {
    public let rootId: String
    public let goalId: String
    public private(set) var activities: [JSONValue] = []
    public private(set) var linkedGroups: [JSONValue] = []
    /// "Logged one-off": activities reaching the goal only through one-off links on it or a descendant.
    public private(set) var oneOffActivities: [JSONValue] = []
    public private(set) var loaded = false
    public private(set) var stale = false
    /// The web's toast after a change ("Activity association removed"), for a few seconds.
    public private(set) var notice: String?
    let app: AppModel

    public init(app: AppModel, rootId: String, goalId: String) {
        self.app = app
        self.rootId = rootId
        self.goalId = goalId
    }

    public func load() async {
        // `include=one_off` adds the one-off-only entries, kept apart from the catalog (useGoalOneOffActivities).
        // A query, not part of the path: APIClient appends the path, which would escape a "?".
        let activities = CachedRead(app: app, path: "\(rootId)/goals/\(goalId)/activities", query: ["include": "one_off"])
        let groups = CachedRead(app: app, path: "\(rootId)/goals/\(goalId)/activity-groups")
        async let a: Void = activities.load()
        async let g: Void = groups.load()
        _ = await (a, g)
        let entries = activities.value?.array ?? []
        self.activities = entries.filter { $0["one_off_only"]?.bool != true }
        oneOffActivities = entries.filter { $0["one_off_only"]?.bool == true }
        linkedGroups = groups.value?.array ?? []
        stale = activities.stale || groups.stale
        loaded = true
    }

    public func show(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(4))
            if notice == text { notice = nil }
        }
    }

    public static func isDirect(_ activity: JSONValue) -> Bool { activity["has_direct_association"]?.bool != false }

    /// The header's counts: Total, Direct, Children, Parent.
    public var counts: (total: Int, direct: Int, children: Int, parent: Int) {
        (activities.count, activities.filter(Self.isDirect).count,
         activities.filter { $0["inherited_from_children"]?.bool == true }.count,
         activities.filter { $0["inherited_from_parent"]?.bool == true }.count)
    }

    /// A group container: its activities, its nested groups, and how many it holds in all.
    public struct GroupNode: Identifiable {
        public let group: JSONValue
        public var children: [GroupNode]
        public var activities: [JSONValue]
        public var id: String { group["id"]?.string ?? "" }
        public var name: String { group["name"]?.string ?? "" }
        public var totalCount: Int { activities.count + children.reduce(0) { $0 + $1.totalCount } }
    }

    /// useActivityAssociatorDerivedData: the groups that hold an activity or are linked, with their
    /// ancestors, as a tree in sort order; and the activities in none of them ("Ungrouped").
    public func tree(groups: [JSONValue]) -> (roots: [GroupNode], ungrouped: [JSONValue]) {
        let byId = Dictionary(groups.compactMap { g in g["id"]?.string.map { ($0, g) } }, uniquingKeysWith: { a, _ in a })
        var relevant = Set(groupIds + activities.compactMap { $0["group_id"]?.string })
        for id in Array(relevant) {
            var cursor = byId[id]?["parent_id"]?.string
            while let parent = cursor, byId[parent] != nil, relevant.insert(parent).inserted {
                cursor = byId[parent]?["parent_id"]?.string
            }
        }
        let kept = groups.filter { relevant.contains($0["id"]?.string ?? "") }
        let order = { (g: JSONValue) in g["sort_order"]?.number ?? 0 }
        func node(_ group: JSONValue) -> GroupNode {
            let id = group["id"]?.string
            return GroupNode(group: group,
                             children: kept.filter { $0["parent_id"]?.string == id }.sorted { order($0) < order($1) }.map(node),
                             activities: activities.filter { $0["group_id"]?.string == id })
        }
        let keptIds = Set(kept.compactMap { $0["id"]?.string })
        let roots = kept.filter { !keptIds.contains($0["parent_id"]?.string ?? "") }.sorted { order($0) < order($1) }.map(node)
        return (roots, activities.filter { !keptIds.contains($0["group_id"]?.string ?? "") })
    }

    public func isLinked(_ groupId: String) -> Bool { groupIds.contains(groupId) }

    /// An activity that comes through a linked group (or one of its descendants) can't be removed alone.
    public func protectedByGroup(_ activity: JSONValue, groups: [JSONValue]) -> Bool {
        activity["from_linked_group"]?.bool == true || linkedAncestor(of: activity, groups: groups) != nil
    }

    func linkedAncestor(of activity: JSONValue, groups: [JSONValue]) -> JSONValue? {
        var cursor = activity["group_id"]?.string
        var seen = Set<String>()
        while let id = cursor, seen.insert(id).inserted, let group = groups.first(where: { $0["id"]?.string == id }) {
            if isLinked(id) { return group }
            cursor = group["parent_id"]?.string
        }
        return nil
    }

    /// PUT …/associations/batch with the direct activities and linked groups.
    func save(activityIds: [String], groupIds: [String]) async throws {
        try await OnlineAction.send(app, "PUT", "\(rootId)/goals/\(goalId)/associations/batch",
                                    body: ["activity_ids": .array(activityIds.map(JSONValue.string)),
                                           "group_ids": .array(groupIds.map(JSONValue.string))])
        await load()
    }

    /// Link rows only (GoalActivitySources.isDirectLink): a group member saved here would become a link.
    var directIds: [String] { activities.filter(GoalActivitySources.isDirectLink).compactMap { $0["id"]?.string } }
    var groupIds: [String] { linkedGroups.compactMap { $0["id"]?.string } }

    /// Adds the activities chosen in the picker to the direct ones (keeping the linked groups).
    public func associate(_ activityIds: [String]) async throws {
        var ids = directIds
        for id in activityIds where !ids.contains(id) { ids.append(id) }
        try await save(activityIds: ids, groupIds: groupIds)
    }

    /// Removes a direct association; one that comes through a linked group can't be removed alone.
    public func remove(_ activity: JSONValue, groups: [JSONValue]) async throws -> String {
        if protectedByGroup(activity, groups: groups) {
            let name = linkedAncestor(of: activity, groups: groups)?["name"]?.string
            throw OnlineAction.Failure(message: "Cannot remove \"\(activity["name"]?.string ?? "")\" directly because it is included via linked activity group\(name.map { " \"\($0)\"" } ?? ""). Unlink the group first.", offline: false)
        }
        let id = activity["id"]?.string ?? ""
        try await save(activityIds: directIds.filter { $0 != id }, groupIds: groupIds)
        let fromChildren = activity["inherited_from_children"]?.bool == true, fromParent = activity["inherited_from_parent"]?.bool == true
        guard fromChildren || fromParent else { return "Activity association removed" }
        let source = fromChildren && fromParent ? "other goals" : fromChildren ? "a child goal" : "the parent goal"
        return "Direct association removed. \"\(activity["name"]?.string ?? "")\" remains inherited from \(source)."
    }

    /// Links a group alongside the goal's others.
    public func linkGroup(_ id: String) async throws {
        guard !isLinked(id) else { return }
        try await save(activityIds: directIds, groupIds: groupIds + [id])
    }

    /// Unlinks a group; the activities that came only through it (or its subgroups) leave with it, and one
    /// also linked directly stays.
    public func unlinkGroup(_ id: String, groups: [JSONValue]) async throws {
        try await save(activityIds: directIds, groupIds: groupIds.filter { $0 != id })
    }

    public func setInheritsFromParent(_ on: Bool) async throws {
        try await OnlineAction.send(app, "PUT", "\(rootId)/goals/\(goalId)", body: ["inherit_parent_activities": .bool(on)])
        await load()
    }
}

extension GoalDetailModel {
    public func makeActivities() -> GoalActivitiesModel { GoalActivitiesModel(app: app, rootId: rootId, goalId: goalId) }
    public var inheritsParentActivities: Bool { Self.field(goal, "inherit_parent_activities")?.bool ?? false }
}
