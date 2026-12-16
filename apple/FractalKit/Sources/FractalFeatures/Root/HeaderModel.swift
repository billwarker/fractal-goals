import FractalAPI
import FractalSync
import Foundation
import Observation

/// What the header shows, as components/layout/NavigationHeader.jsx: the fractal and the others to
/// switch to, and the session action, which opens the session in progress if there is one.
@MainActor
@Observable
public final class HeaderModel {
    public struct ActiveSession: Equatable, Sendable {
        public let id: String
        public let paused: Bool
    }

    public let rootId: String
    public private(set) var fractals: [SelectionModel.Fractal] = []
    public private(set) var activeSession: ActiveSession?
    public private(set) var isAiEnabled = false
    let app: AppModel

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
    }

    public var root: SelectionModel.Fractal? { fractals.first { $0.id == rootId } }
    public var levels: GoalLevels { app.goalLevels(rootId: rootId) }
    public var otherFractals: [SelectionModel.Fractal] { fractals.filter { $0.id != rootId } }

    /// Reading the fractals, the session in progress and the AI status: started by the first header that appears and
    /// kept going, so every page's header (one shared model per fractal, `AppModel.header(rootId:)`) is already filled
    /// in when the page appears, rather than empty until its own reads land.
    @ObservationIgnored private var feed: Task<Void, Never>?

    func stop() {
        feed?.cancel()
        feed = nil
    }

    public func observe() async {
        guard feed == nil else { return }
        feed = Task { [weak self] in
            guard let self else { return }
            async let goals: Void = observeFractals()
            async let sessions: Void = observeSessions()
            async let ai: Void = loadAiStatus()
            _ = await (goals, sessions, ai)
        }
    }

    private func loadAiStatus() async {
        if let pref = app.user?["preferences"]?["ai_enabled"]?.bool { isAiEnabled = pref }
        guard let api = app.account?.api else { return }
        if let res = try? await api.get("ai/connections", as: JSONValue.self) {
            let list = res["connections"]?.array ?? res.array ?? []
            if list.contains(where: { ($0["enabled"]?.bool ?? true) && ($0["has_key"]?.bool ?? true) }) {
                isAiEnabled = true
            }
        }
    }

    private func observeFractals() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await goals in mirror.observe("goal") {
                fractals = goals.filter { ($0.data["attributes"]?["parent_id"] ?? .null).isNull }
                    .map { SelectionModel.fractal($0) }
                    .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
            }
        } catch {}
    }

    private func observeSessions() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            // Only the open ones (an indexed column), as summaries: never every session with its activities.
            for try await sessions in mirror.observe(.init("session", rootId: rootId, open: true, summaries: true)) {
                activeSession = Self.active(sessions.map { ($0.id, $0.data) })
            }
        } catch {}
    }

    /// The server's rule (session_lifecycle_service.get_active_session): the earliest-created
    /// session not completed.
    nonisolated static func active(_ sessions: [(id: String, data: JSONValue)]) -> ActiveSession? {
        let field = { (session: JSONValue, name: String) in session[name] ?? session["attributes"]?[name] }
        let open = sessions.filter { !(field($0.data, "completed")?.bool ?? false) }
        let created = { (session: JSONValue) in field(session, "created_at")?.string ?? "" }
        guard let first = open.min(by: { created($0.data) < created($1.data) }) else { return nil }
        return ActiveSession(id: first.id, paused: field(first.data, "is_paused")?.bool ?? false)
    }

    /// Remembered as the web does, so Selection and the web open this fractal next time.
    public func remember(_ rootId: String) {
        app.rememberRecentRoot(rootId)
    }
}
