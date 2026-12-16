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
    /// Saved surface layouts for this fractal (`GET /{rootId}/surfaces`).
    public private(set) var surfaces: [SurfaceLayout] = []
    public var activeSurfaceId: String?
    /// Goals with recent practice (GET /:rootId/sessions/evidence-goals, as useFlowTreeEvidence): asked
    /// of the server when online, else the last answer this phone kept.
    public private(set) var evidence: Set<String> = []
    public private(set) var activeLineage: Set<String> = []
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

    public struct SurfaceLayout: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let isDefault: Bool
        public let payload: JSONValue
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
        if let cached = (try? app.account?.mirror.cached("surfaces:\(rootId)")) ?? nil {
            surfaces = Self.parseSurfaces(cached)
        }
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
        async let surfaces: Void = loadSurfaces()
        _ = await (goals, programs, evidence, surfaces)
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

    public func loadSurfaces() async {
        guard let account = app.account,
              let answer = try? await account.api.get("\(rootId)/surfaces", as: JSONValue.self) else { return }
        try? account.mirror.cache("surfaces:\(rootId)", answer)
        surfaces = Self.parseSurfaces(answer)
    }

    public func selectSurface(_ id: String?) {
        activeSurfaceId = id
        guard let id, let surface = surfaces.first(where: { $0.id == id }) else { return }
        let config = surface.payload["config"] ?? surface.payload["layout"] ?? surface.payload
        if let view = config["view_settings"] ?? config["viewSettings"] {
            settings = GoalTree.Settings(
                hideCompletedGoals: view["hideCompletedGoals"]?.bool ?? settings.hideCompletedGoals,
                hideInactiveGoals: view["hideInactiveGoals"]?.bool ?? settings.hideInactiveGoals,
                fadeInactiveBranches: view["fadeInactiveBranches"]?.bool ?? settings.fadeInactiveBranches)
        }
        if let m = config["goalsViewMode"]?.string ?? config["goals_view_mode"]?.string, let parsed = ViewMode(rawValue: m) {
            mode = parsed
        }
    }

    public func saveSurface(name: String) async throws {
        let config: JSONValue = [
            "goalsViewMode": .string(mode.rawValue),
            "viewSettings": [
                "hideCompletedGoals": .bool(settings.hideCompletedGoals),
                "hideInactiveGoals": .bool(settings.hideInactiveGoals),
                "fadeInactiveBranches": .bool(settings.fadeInactiveBranches),
            ],
        ]
        let created = try await OnlineAction.send(app, "POST", "\(rootId)/surfaces", body: [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "config": config,
        ])
        await loadSurfaces()
        if let id = created?["id"]?.string { activeSurfaceId = id }
    }

    public func deleteSurface(_ id: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/surfaces/\(id)")
        if activeSurfaceId == id { activeSurfaceId = nil }
        await loadSurfaces()
    }

    private static func parseSurfaces(_ value: JSONValue) -> [SurfaceLayout] {
        let list = value.array ?? value["surfaces"]?.array ?? []
        return list.compactMap { item in
            guard let id = item["id"]?.string, let name = item["name"]?.string else { return nil }
            return SurfaceLayout(id: id, name: name, isDefault: item["is_default"]?.bool ?? false, payload: item)
        }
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
    private var treePositionsCache: (dimensions: TreeLayout.Dimensions, positions: [String: CGPoint])?

    public func treePositions(_ dimensions: TreeLayout.Dimensions) -> [String: CGPoint] {
        if let cached = treePositionsCache, cached.dimensions == dimensions { return cached.positions }
        let positions = Perf.measure("goals.layout") { tree?.treePositions(dimensions) ?? [:] }
        treePositionsCache = (dimensions, positions)
        return positions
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
        guard !goals.isEmpty else { tree = nil; activeLineage = []; return }
        if scopedProgramId != nil && !programsLoaded { return }
        let full = GoalTree(rootId: rootId, goals: goals, levels: levels, settings: .init())
        activeLineage = full.activeLineage(evidence: evidence)
        let scope = scopedProgram.map { scopedGoalIds(for: $0.program) }
        tree = GoalTree(rootId: rootId, goals: goals, levels: levels, settings: settings,
                        activeLineage: activeLineage, scopedGoalIds: scope)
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
