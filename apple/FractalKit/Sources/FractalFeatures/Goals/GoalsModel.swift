import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The Goals page in hierarchy mode (pages/FractalGoals.jsx at phone width), from the phone's copy.
@MainActor
@Observable
public final class GoalsModel {
    public let rootId: String
    public private(set) var tree: GoalTree?
    public private(set) var levels: GoalLevels
    public var settings = GoalTree.Settings() {
        didSet {
            saveSettings()
            rebuild()
        }
    }
    /// Active programs the tree can scope to (FlowTreeOptionsPane).
    public private(set) var activePrograms: [ProgramOption] = []
    public var scopedProgramId: String? {
        didSet {
            saveScopedProgram()
            rebuild()
        }
    }
    /// Goals with recent practice (GET /:rootId/sessions/evidence-goals, as useFlowTreeEvidence): asked
    /// of the server when online, else the last answer this phone kept.
    public private(set) var evidence: Set<String> = []
    public private(set) var activeLineage: Set<String> = []
    /// The time split on each edge (GET /:rootId/goals/time-stats, as useGoalTimeStats): each child's share of
    /// its siblings' activity time, by edge id, over the evidence window or all time.
    public private(set) var timeShares: [String: GoalTimeStats.Share] = [:]
    public private(set) var timeWindowDays: Int?
    private var timeStats: [String: GoalTimeStats.Stat] = [:]
    /// FlowTreeOptionsPane's "Show time split" (on unless turned off) and "Time split over all time".
    public var showTimeSplit = true {
        didSet { UserDefaults.standard.set(!showTimeSplit, forKey: "goals_hide_time_split:\(rootId)") }
    }
    public var timeSplitAllTime = false {
        didSet {
            UserDefaults.standard.set(timeSplitAllTime, forKey: "goals_time_split_all_time:\(rootId)")
            Task { await loadTimeStats() }
        }
    }
    /// Hierarchy (phones' default) or tree; kept per device, as the web keeps goalsViewMode.
    public var mode: ViewMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "goals_view_mode:\(rootId)") }
    }
    let app: AppModel

    public enum ViewMode: String, Sendable {
        case hierarchy, tree
    }

    public struct ProgramOption: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let color: String
        public let program: JSONValue
    }

    /// Every goal under the root, as the phone has them (Goal Detail starts from these).
    public private(set) var goals: [JSONValue] = []
    private var programs: [JSONValue] = []
    private var programsLoaded = false

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
        levels = app.goalLevels(rootId: rootId)
        mode = UserDefaults.standard.string(forKey: "goals_view_mode:\(rootId)").flatMap(ViewMode.init(rawValue:)) ?? .hierarchy
        evidence = Set(evidenceKey.flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? [])
        settings = GoalTree.Settings(
            hideCompletedGoals: UserDefaults.standard.bool(forKey: "goals_hide_completed:\(rootId)"),
            hideInactiveGoals: UserDefaults.standard.bool(forKey: "goals_hide_inactive:\(rootId)"),
            fadeInactiveBranches: UserDefaults.standard.bool(forKey: "goals_fade_inactive:\(rootId)"))
        scopedProgramId = UserDefaults.standard.string(forKey: "goals_scoped_program:\(rootId)")
        showTimeSplit = !UserDefaults.standard.bool(forKey: "goals_hide_time_split:\(rootId)")
        timeSplitAllTime = UserDefaults.standard.bool(forKey: "goals_time_split_all_time:\(rootId)")
    }

    private func saveSettings() {
        UserDefaults.standard.set(settings.hideCompletedGoals, forKey: "goals_hide_completed:\(rootId)")
        UserDefaults.standard.set(settings.hideInactiveGoals, forKey: "goals_hide_inactive:\(rootId)")
        UserDefaults.standard.set(settings.fadeInactiveBranches, forKey: "goals_fade_inactive:\(rootId)")
    }

    private func saveScopedProgram() {
        if let scopedProgramId {
            UserDefaults.standard.set(scopedProgramId, forKey: "goals_scoped_program:\(rootId)")
        } else {
            UserDefaults.standard.removeObject(forKey: "goals_scoped_program:\(rootId)")
        }
    }

    private var evidenceKey: String? { app.account.map { "goal_evidence:\($0.userId):\(rootId)" } }

    public var rootName: String { goals.first { $0["id"]?.string == rootId }?["name"]?.string ?? "" }
    public var root: JSONValue? { goals.first { $0["id"]?.string == rootId } }
    public var scopedProgram: ProgramOption? { activePrograms.first { $0.id == scopedProgramId } }

    public func observe() async {
        async let goals: Void = observeGoals()
        async let programs: Void = observePrograms()
        async let evidence: Void = loadEvidence()
        async let time: Void = loadTimeStats()
        _ = await (goals, programs, evidence, time)
    }

    /// getActiveGoalWindowDaysFromSettings: the root's `active_goal_window_days`, 1 to 90, else 7.
    var activeGoalWindowDays: Int {
        let raw = root.flatMap { GoalActivityLinks.field($0, "progress_settings")?["active_goal_window_days"]?.number }
        guard let raw, raw.isFinite else { return 7 }
        return min(90, max(1, Int(raw.rounded())))
    }

    public func loadTimeStats() async {
        let days = timeSplitAllTime ? nil : activeGoalWindowDays
        guard let api = app.account?.api,
              let answer = try? await api.get("\(rootId)/goals/time-stats", query: ["days": days.map(String.init) ?? "all"],
                                              as: JSONValue.self)
        else { return }
        timeStats = GoalTimeStats.stats(from: answer)
        timeWindowDays = days
        recomputeTimeShares()
    }

    /// Every goal's children, so the shares are over all of a parent's children, not just those shown.
    private func recomputeTimeShares() {
        var children: [String: [String]] = [:]
        for goal in goals where goal["deleted_at"]?.string == nil {
            guard let id = goal["id"]?.string, let parent = GoalActivityLinks.field(goal, "parent_id")?.string else { continue }
            children[parent, default: []].append(id)
        }
        timeShares = GoalTimeStats.siblingShares(children, timeStats)
    }

    /// A goal's name, for the edge details.
    public func goalName(_ id: String) -> String {
        goals.first { $0["id"]?.string == id }?["name"]?.string ?? ""
    }

    /// The edges for hit testing and share labels, per layout (cached with the edges).
    @ObservationIgnored private var edgeHitsCache: (key: EdgesKey, hits: [GoalTree.EdgeHit])?

    public func hierarchyEdgeHits() -> [GoalTree.EdgeHit] { edgeHits(.hierarchy) }

    public func treeEdgeHits(_ dimensions: TreeLayout.Dimensions) -> [GoalTree.EdgeHit] { edgeHits(.tree(dimensions)) }

    private func edgeHits(_ key: EdgesKey) -> [GoalTree.EdgeHit] {
        if let cached = edgeHitsCache, cached.key == key { return cached.hits }
        guard let tree else { return [] }
        let geometry: GoalTree.EdgeGeometry = switch key {
        case .hierarchy: .hierarchy
        case .tree(let dimensions): .tree(positions: treePositions(dimensions), iconSize: TreeLayout.nodeIconSize)
        }
        let hits = tree.edgeHits(geometry)
        edgeHitsCache = (key, hits)
        return hits
    }

    /// The server's window is the fractal's `active_goal_window_days` (7 by default) when none is asked for.
    public func loadEvidence() async {
        guard let api = app.account?.api,
              let answer = try? await api.get("\(rootId)/sessions/evidence-goals", as: JSONValue.self) else { return }
        let ids = (answer["goal_ids"]?.array ?? []).compactMap(\.string)
        evidence = Set(ids)
        if let evidenceKey { UserDefaults.standard.set(ids, forKey: evidenceKey) }
        rebuild()
    }

    /// The levels and completed colours again (they come with the user and the sync, not with the goals).
    public func refreshLevels() {
        let next = app.goalLevels(rootId: rootId)
        guard next != levels else { return }
        levels = next
        rebuild()
    }

    private func observeGoals() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("goal", rootId: rootId) {
                goals = entities.map(\.data)
                levels = app.goalLevels(rootId: rootId)
                rebuildSoon()
            }
        } catch {}
    }

    private func observePrograms() async {
        // A saved scope holds the tree back until the programs are read; if they never can be, draw it unscoped
        // rather than wait forever.
        defer {
            if !programsLoaded {
                programsLoaded = true
                rebuildSoon()
            }
        }
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("program", rootId: rootId) {
                programs = entities.map(\.data)
                programsLoaded = true
                let now = Date()
                activePrograms = programs.compactMap { program in
                    guard let id = program["id"]?.string,
                          ProgramGoalWindow.status(start: program["start_date"]?.string, end: program["end_date"]?.string, on: now) == .active else {
                        return nil
                    }
                    let color = program["color"]?.string ?? program["display_color"]?.string ?? "#3a86ff"
                    return ProgramOption(id: id, name: program["name"]?.string ?? "Program", color: color, program: program)
                }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                // No programs at all is likely a phone that hasn't synced them yet: keep the saved scope until they come.
                if !programs.isEmpty, let scopedProgramId, !activePrograms.contains(where: { $0.id == scopedProgramId }) {
                    self.scopedProgramId = nil
                }
                rebuildSoon()
            }
        } catch {}
    }

    /// Expands a program's goal IDs to include both descendants and ancestors back to the root.
    private func scopedGoalIds(for program: JSONValue) -> Set<String> {
        let byId = Dictionary(uniqueKeysWithValues: goals.compactMap { g in g["id"]?.string.map { ($0, g) } })
        let children = ProgramScope.children(byId)
        let direct = ProgramScope.goalIds(program)
        var included = Set(ProgramGoalWindow.expand(direct, children: children))
        for id in Array(included) {
            var cursor: String? = id
            while let current = cursor {
                included.insert(current)
                cursor = byId[current]?["attributes"]?["parent_id"]?.string ?? byId[current]?["parent_id"]?.string
            }
        }
        included.insert(rootId)
        return included
    }

    /// The tree layout's positions (dagre's), worked out once per tree and size, not on every redraw.
    @ObservationIgnored private var treePositionsCache: (dimensions: TreeLayout.Dimensions, positions: [String: CGPoint])?

    public func treePositions(_ dimensions: TreeLayout.Dimensions) -> [String: CGPoint] {
        if let cached = treePositionsCache, cached.dimensions == dimensions { return cached.positions }
        let positions = Perf.measure("goals.layout") { tree?.treePositions(dimensions) ?? [:] }
        treePositionsCache = (dimensions, positions)
        return positions
    }

    private enum EdgesKey: Equatable {
        case hierarchy
        case tree(TreeLayout.Dimensions)
    }

    /// The connectors' layers, worked out once per tree, lineage and setting; a pan or zoom only maps them.
    @ObservationIgnored private var edgesCache: (key: EdgesKey, edges: GoalEdges)?

    public func hierarchyEdges() -> GoalEdges { edges(.hierarchy) }

    public func treeEdges(_ dimensions: TreeLayout.Dimensions) -> GoalEdges { edges(.tree(dimensions)) }

    private func edges(_ key: EdgesKey) -> GoalEdges {
        if let cached = edgesCache, cached.key == key { return cached.edges }
        guard let tree else { return .empty }
        let geometry: GoalTree.EdgeGeometry = switch key {
        case .hierarchy: .hierarchy
        case .tree(let dimensions): .tree(positions: treePositions(dimensions), iconSize: TreeLayout.nodeIconSize)
        }
        let edges = Perf.measure("goals.edges") {
            tree.edges(geometry, activeLineage: activeLineage, fadeInactiveBranches: settings.fadeInactiveBranches)
        }
        edgesCache = (key, edges)
        return edges
    }

    /// Reads landing together on opening rebuild once, not once each.
    private var rebuildPending = false

    private func rebuildSoon() {
        guard !rebuildPending else { return }
        rebuildPending = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            rebuildPending = false
            rebuild()
        }
    }

    private func rebuild() {
        let timing = Perf.begin("goals.rebuild", "\(goals.count)")
        defer { Perf.end(timing) }
        treePositionsCache = nil
        edgesCache = nil
        edgeHitsCache = nil
        recomputeTimeShares()
        guard !goals.isEmpty else { tree = nil; activeLineage = []; return }
        if scopedProgramId != nil && !programsLoaded { return }
        let full = GoalTree(rootId: rootId, goals: goals, levels: levels, settings: .init())
        activeLineage = full.activeLineage(evidence: evidence)
        let scope = scopedProgram.map { scopedGoalIds(for: $0.program) }
        tree = GoalTree(rootId: rootId, goals: goals, levels: levels, settings: settings,
                        activeLineage: activeLineage, scopedGoalIds: scope)
    }

    /// FlowTree.jsx's empty states, when the tree draws no goals: the scoped program's, else hiding inactive
    /// goals'. Anything else leaves the canvas empty, as the web does.
    public var emptyState: (title: String, description: String)? {
        guard let tree else { return nil }
        return Self.emptyState(visibleGoals: tree.nodes.count, scopedProgramName: scopedProgram?.name,
                               hideInactiveGoals: settings.hideInactiveGoals)
    }

    static func emptyState(visibleGoals: Int, scopedProgramName: String?,
                           hideInactiveGoals: Bool) -> (title: String, description: String)? {
        guard visibleGoals == 0 else { return nil }
        if let scopedProgramName {
            return ("No visible goals in \(scopedProgramName)", "Show inactive or completed goals, or associate goals with this program.")
        }
        if hideInactiveGoals {
            return ("No active goals in this view",
                    "Show inactive goals or add a smaller goal beneath your ultimate goal to keep building the tree.")
        }
        return nil
    }

    /// True when the node should be dimmed because "Fade inactive branches" is on.
    public func isFaded(_ nodeId: String) -> Bool {
        settings.fadeInactiveBranches && nodeId != rootId && !activeLineage.contains(nodeId)
    }

    /// Today in the user's timezone (Settings → General), else the phone's.
    public var today: String {
        GoalTiming.today(in: app.timeZone)
    }

    /// FlowTreeNode's meta line: the completed date, else "Age: …" and the due date.
    public func meta(_ node: GoalTree.Node) -> (completed: String?, age: String?, due: GoalTiming.Due?) {
        if node.completed {
            let date = node.completedAt.flatMap(SessionCardContent.parseDate)
            return (date.map { "Completed: \($0.formatted(.dateTime.month(.abbreviated).day()))" }, nil, nil)
        }
        let created = node.createdAt.flatMap(SessionCardContent.parseDate)
        return (nil, GoalTiming.ageLabel(createdAt: created).map { "Age: \($0)" }, GoalTiming.due(deadline: node.deadline, today: today))
    }
}
