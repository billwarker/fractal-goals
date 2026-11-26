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
        didSet { rebuild() }
    }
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
    private var goals: [JSONValue] = []

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
        levels = app.goalLevels(rootId: rootId)
        mode = UserDefaults.standard.string(forKey: "goals_view_mode:\(rootId)").flatMap(ViewMode.init(rawValue:)) ?? .hierarchy
        evidence = Set(evidenceKey.flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? [])
    }

    private var evidenceKey: String? { app.account.map { "goal_evidence:\($0.userId):\(rootId)" } }

    public var rootName: String { goals.first { $0["id"]?.string == rootId }?["name"]?.string ?? "" }
    public var root: JSONValue? { goals.first { $0["id"]?.string == rootId } }

    public func observe() async {
        async let goals: Void = observeGoals()
        async let evidence: Void = loadEvidence()
        _ = await (goals, evidence)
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

    private func observeGoals() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("goal", rootId: rootId) {
                goals = entities.map(\.data)
                levels = app.goalLevels(rootId: rootId)
                rebuild()
            }
        } catch {}
    }

    private func rebuild() {
        tree = goals.isEmpty ? nil : GoalTree(rootId: rootId, goals: goals, levels: levels, settings: settings)
        activeLineage = tree?.activeLineage(evidence: evidence) ?? []
    }

    /// Today in the user's timezone (Settings → General), else the phone's.
    public var today: String {
        let zone = app.user?["timezone"]?.string ?? app.user?["preferences"]?["timezone"]?.string
        return GoalTiming.today(in: zone.flatMap(TimeZone.init(identifier:)) ?? .current)
    }

    /// FlowTreeNode's meta line: the completed date, else "Age: …" and the due date.
    public func meta(_ node: GoalTree.Node) -> (completed: String?, age: String?, due: GoalTiming.Due?) {
        if node.completed {
            let date = node.completedAt.flatMap(ISO8601DateFormatter().date(from:))
            return (date.map { "Completed: \($0.formatted(.dateTime.month(.abbreviated).day()))" }, nil, nil)
        }
        let created = node.createdAt.flatMap(ISO8601DateFormatter().date(from:))
        return (nil, GoalTiming.ageLabel(createdAt: created).map { "Age: \($0)" }, GoalTiming.due(deadline: node.deadline, today: today))
    }
}
