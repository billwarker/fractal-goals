import FractalAPI
import FractalDomain
import Foundation
import Observation

/// pages/ManageActivities.jsx: the fractal's activities or circuits, grouped as the activity groups
/// nest, with search; the activity, group and circuit builders; metrics and tags. Activities and groups
/// come from this phone's copy; circuits, usage, metrics and tags from the server (kept for offline).
/// Every change is a direct request, as on the web, so it needs a connection.
@MainActor
@Observable
public final class ActivitiesModel {
    public let rootId: String
    public private(set) var activities: [JSONValue] = []
    public private(set) var groups: [JSONValue] = []
    public private(set) var goals: [JSONValue] = []
    public private(set) var loaded = false
    public let circuits: CachedRead
    public let summary: CachedRead
    public let metrics: CachedRead
    public let tags: CachedRead
    let app: AppModel

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
        circuits = CachedRead(app: app, path: "\(rootId)/circuits")
        summary = CachedRead(app: app, path: "\(rootId)/sessions/activity-instantiation-summary")
        metrics = CachedRead(app: app, path: "\(rootId)/fractal-metrics")
        tags = CachedRead(app: app, path: "\(rootId)/activity-tags", query: ["include_archived": "true"])
    }

    public func observe() async {
        async let reads: Void = refresh()
        async let activities: Void = observe("activity") { self.activities = $0.sorted { Self.name($0) < Self.name($1) }; self.loaded = true }
        async let groups: Void = observe("activity_group") { self.groups = $0 }
        async let goals: Void = observe("goal") { self.goals = $0 }
        _ = await (reads, activities, groups, goals)
    }

    private func observe(_ type: String, _ assign: @escaping @MainActor ([JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(type, rootId: rootId) {
                assign(entities.map(\.data).filter { $0["deleted_at"]?.string == nil })
            }
        } catch {}
    }

    public func refresh() async {
        async let circuits: Void = circuits.load()
        async let summary: Void = summary.load()
        async let metrics: Void = metrics.load()
        async let tags: Void = tags.load()
        _ = await (circuits, summary, metrics, tags)
    }

    nonisolated static func name(_ item: JSONValue) -> String { item["name"]?.string?.lowercased() ?? "" }

    public var circuitList: [JSONValue] {
        (circuits.value?.array ?? circuits.value?["circuits"]?.array ?? []).filter { $0["archived"]?.bool != true }
    }

    public var metricList: [JSONValue] { metrics.value?.array ?? metrics.value?["metrics"]?.array ?? [] }

    /// The goals an activity can be linked to, in tree order with their depth.
    public var goalOptions: [(goal: JSONValue, depth: Int)] {
        GoalTree(rootId: rootId, goals: goals, levels: app.goalLevels(rootId: rootId)).nodes.map { ($0.goal, $0.depth) }
    }

    public var goalLevels: GoalLevels { app.goalLevels(rootId: rootId) }

    public struct GoalLevelSummary: Equatable, Sendable {
        public let type: String
        public let label: String
        public let direct: Int
        public let inherited: Int
    }

    /// activityBuilderUtils.buildGoalAssociationSummary: direct and inherited counts per goal level.
    public func goalAssociationSummary(for selectedGoalIds: [String]) -> [GoalLevelSummary] {
        guard !selectedGoalIds.isEmpty else { return [] }
        let selected = Set(selectedGoalIds)
        var childrenByParent: [String: [String]] = [:]
        for goal in goals {
            guard let id = goal["id"]?.string,
                  let parentId = goal["attributes"]?["parent_id"]?.string ?? goal["parent_id"]?.string else { continue }
            childrenByParent[parentId, default: []].append(id)
        }
        var memo: [String: Bool] = [:]
        func hasSelectedDescendant(_ id: String) -> Bool {
            if let cached = memo[id] { return cached }
            memo[id] = false
            for child in childrenByParent[id] ?? [] {
                if selected.contains(child) || hasSelectedDescendant(child) {
                    memo[id] = true
                    return true
                }
            }
            return false
        }
        var counts: [String: (direct: Int, inherited: Int)] = [:]
        for goal in goals {
            guard let id = goal["id"]?.string,
                  let type = goal["attributes"]?["type"]?.string ?? goal["type"]?.string else { continue }
            let isDirect = selected.contains(id)
            let isInherited = !isDirect && hasSelectedDescendant(id)
            guard isDirect || isInherited else { continue }
            var entry = counts[type] ?? (0, 0)
            if isDirect { entry.direct += 1 }
            if isInherited { entry.inherited += 1 }
            counts[type] = entry
        }
        let order: [(String, String)] = [
            ("UltimateGoal", "Ultimate"), ("LongTermGoal", "Long Term"), ("MidTermGoal", "Mid Term"),
            ("ShortTermGoal", "Short Term"), ("ImmediateGoal", "Immediate"),
        ]
        return order.compactMap { type, label in
            guard let entry = counts[type] else { return nil }
            return GoalLevelSummary(type: type, label: label, direct: entry.direct, inherited: entry.inherited)
        }
    }

    /// CatalogueUsageMetadata's summary for an activity: instances, last used, average duration.
    public func usage(activity id: String) -> JSONValue? { summary.value?["summary_by_activity"]?[id] }

    // MARK: useManageActivitiesCatalogue

    public struct Catalogue: Equatable, Sendable {
        public var childGroups: [String: [JSONValue]]
        public var itemsByGroup: [String: [JSONValue]]
        public var rootGroups: [JSONValue]
        public var hasSearch: Bool
        public var resultCount: Int

        public static let root = "__root__"
        public static let ungrouped = "__ungrouped__"

        public func children(of group: String) -> [JSONValue] { childGroups[group] ?? [] }
        public func items(in group: String) -> [JSONValue] { itemsByGroup[group] ?? [] }
    }

    nonisolated static func order(_ groups: [JSONValue]) -> [JSONValue] {
        groups.sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
    }

    nonisolated static func childMap(_ groups: [JSONValue]) -> [String: [JSONValue]] {
        Dictionary(grouping: groups) { $0["parent_id"]?.string ?? Catalogue.root }.mapValues(order)
    }

    /// The groups an item sits in, or under (circuits show only populated branches).
    nonisolated static func populated(_ groups: [JSONValue], _ items: [JSONValue]) -> [JSONValue] {
        let byId = Dictionary(groups.compactMap { group in group["id"]?.string.map { ($0, group) } }, uniquingKeysWith: { first, _ in first })
        var ids = Set<String>()
        for item in items {
            var current = item["group_id"]?.string
            var visited = Set<String>()
            while let id = current, visited.insert(id).inserted, let group = byId[id] {
                ids.insert(id)
                current = group["parent_id"]?.string
            }
        }
        return groups.filter { ids.contains($0["id"]?.string ?? "") }
    }

    /// useManageActivitiesCatalogue: a group whose name matches shows with everything under it; an item
    /// whose name matches shows with the groups above it.
    public nonisolated static func catalogue(items: [JSONValue], groups allGroups: [JSONValue], search: String,
                                             includeEmptyGroups: Bool) -> Catalogue {
        let groups = includeEmptyGroups ? allGroups : populated(allGroups, items)
        let children = childMap(groups)
        let byGroup = Dictionary(grouping: items) { $0["group_id"]?.string ?? Catalogue.ungrouped }
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else {
            return Catalogue(childGroups: children, itemsByGroup: byGroup, rootGroups: children[Catalogue.root] ?? [],
                             hasSearch: false, resultCount: items.count + groups.count)
        }
        let byId = Dictionary(groups.compactMap { group in group["id"]?.string.map { ($0, group) } }, uniquingKeysWith: { first, _ in first })
        var visible = Set<String>()
        var scope = Set<String>()
        var direct = 0
        func addAncestors(_ id: String) {
            var current = byId[id]
            while let group = current, let groupId = group["id"]?.string {
                visible.insert(groupId)
                current = group["parent_id"]?.string.flatMap { byId[$0] }
            }
        }
        func addDescendants(_ id: String) {
            scope.insert(id)
            visible.insert(id)
            for child in children[id] ?? [] { if let childId = child["id"]?.string { addDescendants(childId) } }
        }
        for group in groups where (group["name"]?.string ?? "").lowercased().contains(query) {
            guard let id = group["id"]?.string else { continue }
            direct += 1
            addAncestors(id)
            addDescendants(id)
        }
        var count = direct
        var filtered: [String: [JSONValue]] = [:]
        for item in items {
            let matches = (item["name"]?.string ?? "").lowercased().contains(query)
            let groupId = item["group_id"]?.string
            guard matches || groupId.map(scope.contains) == true else { continue }
            filtered[groupId ?? Catalogue.ungrouped, default: []].append(item)
            if matches { count += 1 }
            if let groupId { addAncestors(groupId) }
        }
        var filteredChildren: [String: [JSONValue]] = [:]
        for id in visible {
            guard let group = byId[id] else { continue }
            let parent = group["parent_id"]?.string.flatMap { visible.contains($0) ? $0 : nil } ?? Catalogue.root
            filteredChildren[parent, default: []].append(group)
        }
        filteredChildren = filteredChildren.mapValues(order)
        return Catalogue(childGroups: filteredChildren, itemsByGroup: filtered, rootGroups: filteredChildren[Catalogue.root] ?? [],
                         hasSearch: true, resultCount: count)
    }

    /// buildGroupReorderPayload: every group id, a top-level group moved one place up or down, each
    /// followed by its descendants in order. Nil when it can't move.
    public nonisolated static func reorder(_ groups: [JSONValue], moving id: String, up: Bool) -> [String]? {
        guard let moving = groups.first(where: { $0["id"]?.string == id }), moving["parent_id"]?.string == nil else { return nil }
        var roots = order(groups.filter { $0["parent_id"]?.string == nil })
        guard let index = roots.firstIndex(where: { $0["id"]?.string == id }) else { return nil }
        let target = up ? index - 1 : index + 1
        guard roots.indices.contains(target) else { return nil }
        roots.swapAt(index, target)
        let children = childMap(groups)
        var ordered: [String] = []
        func visit(_ group: JSONValue) {
            guard let groupId = group["id"]?.string else { return }
            ordered.append(groupId)
            (children[groupId] ?? []).forEach(visit)
        }
        roots.forEach(visit)
        return ordered
    }

    /// The groups in tree order, each with its breadcrumb ("Technique / Scales"), for group choosers.
    public var groupChoices: [(id: String, label: String)] {
        let children = Self.childMap(groups)
        let byId = Dictionary(groups.compactMap { group in group["id"]?.string.map { ($0, group) } }, uniquingKeysWith: { first, _ in first })
        var result: [(String, String)] = []
        func breadcrumb(_ id: String) -> String {
            var names: [String] = []
            var current = byId[id]
            var seen = Set<String>()
            while let group = current, let groupId = group["id"]?.string, seen.insert(groupId).inserted {
                names.insert(group["name"]?.string ?? "", at: 0)
                current = group["parent_id"]?.string.flatMap { byId[$0] }
            }
            return names.joined(separator: " - ")
        }
        func visit(_ group: JSONValue) {
            guard let id = group["id"]?.string else { return }
            result.append((id, breadcrumb(id)))
            (children[id] ?? []).forEach(visit)
        }
        (children[Catalogue.root] ?? []).forEach(visit)
        return result
    }

    // MARK: Writes

    /// Saves an activity; the server's copy of it, so whoever asked for a new one can use it at once.
    @discardableResult
    public func save(activity id: String?, _ draft: ActivityDraft) async throws -> JSONValue? {
        let payload = draft.payload
        let saved = id == nil
            ? try await OnlineAction.send(app, "POST", "\(rootId)/activities", body: payload)
            : try await OnlineAction.send(app, "PUT", "\(rootId)/activities/\(id ?? "")", body: payload)
        await summary.load()
        return saved
    }

    /// Dropping an activity on a group (ManageActivities handleDrop): only its group changes.
    public func move(activity id: String, toGroup groupId: String?) async throws {
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activities/\(id)", body: ["group_id": groupId.map(JSONValue.string) ?? .null])
    }

    public func delete(activity id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/activities/\(id)")
    }

    /// GroupBuilderModal: name, description and parent; linked goals go in their own request after.
    public func save(group id: String?, name: String, description: String, parentId: String?, goalIds: [String]?) async throws {
        let body: JSONValue = ["name": .string(name), "description": .string(description),
                               "parent_id": parentId.map(JSONValue.string) ?? .null]
        let answer = id == nil
            ? try await OnlineAction.send(app, "POST", "\(rootId)/activity-groups", body: body)
            : try await OnlineAction.send(app, "PUT", "\(rootId)/activity-groups/\(id ?? "")", body: body)
        if let goalIds, let groupId = id ?? answer?["id"]?.string {
            _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-groups/\(groupId)/goals",
                                            body: ["goal_ids": .array(goalIds.map(JSONValue.string))])
        }
    }

    public func delete(group id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/activity-groups/\(id)")
    }

    public func move(group id: String, up: Bool) async throws {
        guard let ordered = Self.reorder(groups, moving: id, up: up) else { return }
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activity-groups/reorder", body: ["group_ids": .array(ordered.map(JSONValue.string))])
    }

    /// CircuitBuilderModal's payload: name, description, group and the ordered slots. Returns the circuit created, if
    /// any, so the template builder can add it to the section it was made from.
    @discardableResult
    public func save(circuit: JSONValue?, name: String, description: String, groupId: String?, slots: [JSONValue]) async throws -> JSONValue? {
        var body: [String: JSONValue] = ["name": .string(name), "description": .string(description),
                                         "group_id": groupId.map(JSONValue.string) ?? .null, "slots": .array(slots)]
        if let id = circuit?["id"]?.string {
            if let version = circuit?["version"], !version.isNull { body["version"] = version }
            _ = try await OnlineAction.send(app, "PATCH", "\(rootId)/circuits/\(id)", body: .object(body))
            await circuits.load()
            return nil
        }
        let created = try await OnlineAction.send(app, "POST", "\(rootId)/circuits", body: .object(body))
        await circuits.load()
        return created
    }

    public func archive(circuit id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/circuits/\(id)")
        await circuits.load()
    }

    /// ManageMetricsModal / ActivityMetricsSection: a fractal metric created or changed.
    @discardableResult
    public func save(metric id: String?, _ body: JSONValue) async throws -> JSONValue? {
        let saved: JSONValue?
        if let id {
            saved = try await OnlineAction.send(app, "PUT", "\(rootId)/fractal-metrics/\(id)", body: body)
        } else {
            saved = try await OnlineAction.send(app, "POST", "\(rootId)/fractal-metrics", body: body)
        }
        await metrics.load()
        return saved
    }

    public func delete(metric id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/fractal-metrics/\(id)")
        await metrics.load()
    }

    /// ManageActivityTagsModal: a tag created, renamed or recoloured, archived or restored.
    public func save(tag: JSONValue?, name: String, color: String, familyId: String?) async throws {
        var body: [String: JSONValue] = ["name": .string(TagNames.canonical(name)), "color": .string(color),
                                         "family_id": familyId.map(JSONValue.string) ?? .null]
        if let id = tag?["id"]?.string {
            if let version = tag?["version"], !version.isNull { body["version"] = version }
            _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activity-tags/\(id)", body: .object(body))
        } else {
            _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags", body: .object(body))
        }
        await tags.load()
    }

    public func setArchived(tag: JSONValue, _ archived: Bool) async throws {
        guard let id = tag["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/\(id)/\(archived ? "archive" : "restore")",
                                        body: ["version": tag["version"] ?? .null])
        await tags.load()
    }

    /// PUT …/activity-tag-families/order: tag groups in their new order.
    public func reorderFamilies(ids: [String]) async throws {
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activity-tag-families/order",
                                        body: ["family_ids": .array(ids.map(JSONValue.string))])
        await tags.load()
    }

    /// PUT …/activity-tags/order: a family's tags (or the unfamilied ones) in their new order.
    public func reorderTags(familyId: String?, ids: [String]) async throws {
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activity-tags/order",
                                        body: ["family_id": familyId.map(JSONValue.string) ?? .null,
                                               "tag_ids": .array(ids.map(JSONValue.string))])
        await tags.load()
    }

    /// GET …/activity-tags/<id>/impact: what deleting the tag would remove (its `usage`).
    public func tagImpact(_ tag: JSONValue) async throws -> JSONValue? {
        guard let id = tag["id"]?.string else { return nil }
        return try await OnlineAction.send(app, "GET", "\(rootId)/activity-tags/\(id)/impact")
    }

    /// POST …/activity-tags/<id>/hard-delete, confirmed by the tag's name.
    public func hardDelete(tag: JSONValue, confirmation: String) async throws {
        guard let id = tag["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/\(id)/hard-delete",
                                        body: ["version": tag["version"] ?? .null, "confirmation_name": .string(confirmation)])
        await tags.load()
    }

    /// The merge payload ManageActivityTagsModal sends: the source becomes the target.
    public nonisolated static func mergePayload(source: JSONValue, target: JSONValue) -> JSONValue {
        let sourceId = source["id"]?.string ?? "", targetId = target["id"]?.string ?? ""
        return ["target_id": .string(targetId), "source_ids": [.string(sourceId)],
                "versions": .object([targetId: target["version"] ?? .null, sourceId: source["version"] ?? .null])]
    }

    /// POST …/activity-tags/merge-preview: the target's activities and usage after the merge.
    public func previewMerge(_ payload: JSONValue) async throws -> JSONValue? {
        try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/merge-preview", body: payload)
    }

    public func merge(_ payload: JSONValue) async throws {
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/merge", body: payload)
        await tags.load()
    }

    /// ManageActivityTagsModal's resultCount: distinct tagged instances (a tag on an instance and its sets once).
    public nonisolated static func tagResults(_ usage: JSONValue?) -> Int {
        if let tagged = usage?["tagged_instances"]?.number { return Int(tagged) }
        return Int((usage?["instances"]?.number ?? 0) + (usage?["sets"]?.number ?? 0))
    }

    /// usageLabel: "3 instances", or "Unused".
    public nonisolated static func tagUsageLabel(_ usage: JSONValue?) -> String {
        let count = tagResults(usage)
        return count > 0 ? "\(count) instance\(count == 1 ? "" : "s")" : "Unused"
    }

    public func save(family: JSONValue?, name: String, singleSelect: Bool) async throws {
        var body: [String: JSONValue] = ["name": .string(TagNames.canonical(name)), "single_select": .bool(singleSelect)]
        if let id = family?["id"]?.string {
            body["version"] = family?["version"] ?? .null
            _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activity-tag-families/\(id)", body: .object(body))
        } else {
            _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tag-families", body: .object(body))
        }
        await tags.load()
    }

    public func delete(family: JSONValue) async throws {
        guard let id = family["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/activity-tag-families/\(id)", body: ["version": family["version"] ?? .null])
        await tags.load()
    }
}

/// ActivityBuilderForm's state (activityBuilderUtils.getInitialActivityBuilderState) and its payload
/// (utils/activityBuilder.buildActivityPayload).
public struct ActivityDraft: Equatable, Sendable {
    public struct Metric: Equatable, Sendable, Identifiable {
        public var id: String?
        public var fractalMetricId: String?
        public var name = ""
        public var unit = ""
        public var isBestSet = false
        public var multiplicative = true
        public var trackProgress = true
        public var key = UUID()

        public init(id: String? = nil, fractalMetricId: String? = nil, name: String = "", unit: String = "",
                    isBestSet: Bool = false, multiplicative: Bool = true, trackProgress: Bool = true) {
            self.id = id
            self.fractalMetricId = fractalMetricId
            self.name = name
            self.unit = unit
            self.isBestSet = isBestSet
            self.multiplicative = multiplicative
            self.trackProgress = trackProgress
        }

        public static func == (lhs: Metric, rhs: Metric) -> Bool {
            lhs.id == rhs.id && lhs.fractalMetricId == rhs.fractalMetricId && lhs.name == rhs.name && lhs.unit == rhs.unit
                && lhs.isBestSet == rhs.isBestSet && lhs.multiplicative == rhs.multiplicative && lhs.trackProgress == rhs.trackProgress
        }
    }

    public struct Split: Equatable, Sendable {
        public var id: String?
        public var name: String
        public init(id: String? = nil, name: String) { self.id = id; self.name = name }
    }

    public static let maxMetrics = 3
    public static let maxSplits = 5

    public var name = ""
    public var description = ""
    public var metrics: [Metric] = [Metric()]
    public var hasSets = false
    public var hasMetrics = true
    public var hasSplits = false
    public var splits: [Split] = [Split(name: "Split #1"), Split(name: "Split #2")]
    public var groupId = ""
    public var goalIds: [String] = []
    public var trackProgress = true
    public var deltaDisplayMode: String?

    public init() {}

    /// From a stored definition; `copy` makes prepareActivityDefinitionCopy's "(Copy)" with no ids.
    public init(_ activity: JSONValue, copy: Bool = false) {
        let metricDefinitions = activity["metric_definitions"]?.array ?? []
        let splitDefinitions = activity["split_definitions"]?.array ?? []
        name = copy ? "\(activity["name"]?.string ?? "Untitled Activity") (Copy)" : activity["name"]?.string ?? ""
        description = activity["description"]?.string ?? ""
        metrics = metricDefinitions.isEmpty ? [Metric()] : metricDefinitions.map {
            Metric(id: copy ? nil : $0["id"]?.string, fractalMetricId: $0["fractal_metric_id"]?.string,
                   name: $0["name"]?.string ?? "", unit: $0["unit"]?.string ?? "",
                   isBestSet: $0["is_best_set_metric"]?.bool ?? false, multiplicative: $0["is_multiplicative"]?.bool ?? true,
                   trackProgress: $0["track_progress"]?.bool != false)
        }
        hasSets = activity["has_sets"]?.bool ?? false
        hasMetrics = !metricDefinitions.isEmpty || (activity["has_metrics"]?.bool ?? false)
        hasSplits = activity["has_splits"]?.bool ?? false
        if !splitDefinitions.isEmpty {
            splits = splitDefinitions.map { Split(id: copy ? nil : $0["id"]?.string, name: $0["name"]?.string ?? "") }
        }
        groupId = activity["group_id"]?.string ?? ""
        goalIds = (activity["associated_goal_ids"]?.array ?? []).compactMap(\.string)
        trackProgress = activity["track_progress"]?.bool != false
        deltaDisplayMode = activity["delta_display_mode"]?.string
    }

    /// normalizeMetricRows: blank rows drop; a row needs both name and unit.
    public func validMetrics() -> Result<[Metric], DraftError> {
        var result: [Metric] = []
        for (index, metric) in metrics.enumerated() {
            let name = metric.name.trimmingCharacters(in: .whitespaces)
            let unit = metric.unit.trimmingCharacters(in: .whitespaces)
            if name.isEmpty && unit.isEmpty { continue }
            if name.isEmpty || unit.isEmpty { return .failure(DraftError(message: "Metric \(index + 1) must include both name and unit.")) }
            var row = metric
            row.name = name
            row.unit = unit
            result.append(row)
        }
        return .success(result)
    }

    public struct DraftError: Error, Equatable, Sendable { public let message: String }

    /// Stored metrics this edit drops (their history stays, but new sessions won't show them).
    public func removedMetrics(from activity: JSONValue?) -> [String] {
        let kept = Set((try? validMetrics().get())?.compactMap(\.id) ?? [])
        return (activity?["metric_definitions"]?.array ?? []).filter { metric in
            metric["id"]?.string.map { !kept.contains($0) } ?? false
        }.compactMap { $0["name"]?.string }
    }

    /// buildActivityPayload.
    public var payload: JSONValue {
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let metricRows: [JSONValue] = (try? validMetrics().get() ?? [])?.map { metric in
            var row: [String: JSONValue] = ["name": .string(metric.name), "unit": .string(metric.unit),
                                            "is_best_set_metric": .bool(metric.isBestSet), "is_multiplicative": .bool(metric.multiplicative),
                                            "track_progress": .bool(metric.trackProgress)]
            if let id = metric.id { row["id"] = .string(id) }
            if let fractal = metric.fractalMetricId { row["fractal_metric_id"] = .string(fractal) }
            return .object(row)
        } ?? []
        let splitRows: [JSONValue] = splits.compactMap { split in
            let name = trimmed(split.name)
            guard !name.isEmpty else { return nil }
            var row: [String: JSONValue] = ["name": .string(name)]
            if let id = split.id { row["id"] = .string(id) }
            return .object(row)
        }
        let progress = hasMetrics && trackProgress
        return [
            "name": .string(name), "description": .string(description),
            "metrics": .array(hasMetrics ? metricRows : []), "splits": .array(hasSplits ? splitRows : []),
            "has_sets": .bool(hasSets), "has_metrics": .bool(hasMetrics), "has_splits": .bool(hasSplits),
            "group_id": groupId.isEmpty ? .null : .string(groupId),
            "goal_ids": .array(goalIds.filter { !$0.isEmpty }.map(JSONValue.string)),
            "track_progress": .bool(progress),
            "delta_display_mode": progress ? deltaDisplayMode.map(JSONValue.string) ?? .null : .null,
        ]
    }

    /// The best-set flag is one metric's; progress off clears it, and choosing it turns progress on.
    public mutating func setBestSet(_ index: Int, _ on: Bool) {
        for i in metrics.indices { metrics[i].isBestSet = i == index ? on : (on ? false : metrics[i].isBestSet) }
        if on { metrics[index].trackProgress = true }
    }

    public mutating func setMetricProgress(_ index: Int, _ on: Bool) {
        metrics[index].trackProgress = on
        if !on { metrics[index].isBestSet = false }
    }

    public mutating func setHasMetrics(_ on: Bool) {
        hasMetrics = on
        trackProgress = on
        if !on { deltaDisplayMode = nil }
    }
}

/// utils/durationStats.formatAverageDuration and CatalogueUsageMetadata's date.
public enum CatalogueFormat {
    public static func averageDuration(_ seconds: Double?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = Int((Double(total % 3600) / 60).rounded())
        if hours > 0 && minutes > 0 { return "\(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h" }
        if minutes > 0 { return "\(minutes)m" }
        return "<1m"
    }

    public static func lastUsed(_ timestamp: String?) -> String {
        guard let timestamp, let date = SessionCardContent.parseDate(timestamp) else { return "Never" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "17 instances • Last used: Nov 28, 2026 • Avg: 11m".
    public static func usage(_ summary: JSONValue?) -> String {
        let count = Int(summary?["instance_count"]?.number ?? 0)
        return "\(count) instance\(count == 1 ? "" : "s")  •  Last used: \(lastUsed(summary?["last_used_at"]?.string))  •  Avg: \(averageDuration(summary?["average_duration_seconds"]?.number) ?? "—")"
    }
}
