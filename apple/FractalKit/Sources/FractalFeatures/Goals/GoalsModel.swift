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
    let app: AppModel
    private var goals: [JSONValue] = []

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
        levels = app.goalLevels(rootId: rootId)
    }

    public var rootName: String { goals.first { $0["id"]?.string == rootId }?["name"]?.string ?? "" }
    public var root: JSONValue? { goals.first { $0["id"]?.string == rootId } }

    public func observe() async {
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
