import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The Sessions page and its query (pages/Sessions.jsx, hooks/useSessionsPageFilters.js): by default the
/// last 90 days, newest first, ten at a time, from the phone's copy.
@MainActor
@Observable
public final class SessionsModel {
    public let rootId: String
    /// Every session in the query, newest first, as summaries (`Mirror.summary(of:)`): enough to filter, count
    /// and chart them. Only the shown page is read whole (`whole`), for its cards' activities.
    public private(set) var all: [JSONValue] = []
    private var whole: [String: JSONValue] = [:]
    private var wholeIds: [String] = []
    private var wholeTask: Task<Void, Never>?
    /// The pages loaded so far: Load More adds ten.
    public private(set) var shown = SessionsModel.pageSize
    public var selectedId: String?
    public private(set) var activities: [String: JSONValue] = [:]
    public private(set) var groups: [JSONValue] = []
    /// The fractal's `progress_settings.delta_display_mode`.
    public private(set) var rootDeltaMode: String?
    public private(set) var loaded = false
    /// The filter pane's query; changing it starts the list again from its first page.
    public var query = SessionQuery() {
        didSet {
            guard query != oldValue else { return }
            Self.savedQueries[rootId] = query
            shown = Self.pageSize
            rebuild()
        }
    }
    private static var savedQueries: [String: SessionQuery] = [:]
    public private(set) var heatmap: SessionQuery.Heatmap?
    public private(set) var goals: [String: JSONValue] = [:]
    let app: AppModel
    public static let pageSize = 10
    private var sessions: [JSONValue] = []

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
        if let saved = Self.savedQueries[rootId] { query = saved }
    }

    /// The shown page's cards, worked out when the list or its sessions change, not on every redraw.
    public private(set) var cards: [SessionCardContent] = []

    private func refreshCards() {
        cards = all.prefix(shown).map { summary in SessionCardContent(session: summary["id"]?.string.flatMap { whole[$0] } ?? summary) }
    }
    public var hasMore: Bool { all.count > shown }
    /// "Load 10 More Sessions", or fewer at the end.
    public var loadMoreLabel: String { "Load \(min(Self.pageSize, all.count - shown)) More Sessions" }
    public var showingLabel: String { "Showing \(cards.count) of \(all.count) sessions" }

    public func loadMore() {
        shown += Self.pageSize
        refreshCards()
        followShown()
    }

    public var timeZone: TimeZone {
        app.timeZone
    }

    public func observe() async {
        async let sessions: Void = observeSessions()
        async let activities: Void = observeActivities()
        async let groups: Void = observeGroups()
        async let root: Void = observeRoot()
        _ = await (sessions, activities, groups, root)
    }

    private func observeSessions() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(.init("session", rootId: rootId, summaries: true)) {
                sessions = entities.map(\.data)
                loaded = true
                rebuildSoon()
            }
        } catch {}
    }

    private func observeActivities() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity", rootId: rootId) {
                activities = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                rebuildSoon()
            }
        } catch {}
    }

    private func observeGroups() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity_group", rootId: rootId) {
                groups = entities.map(\.data)
                rebuildSoon()
            }
        } catch {}
    }

    private func observeRoot() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("goal", rootId: rootId) {
                goals = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                rebuildSoon()
                let root = entities.first { $0.id == rootId }?.data
                rootDeltaMode = (root?["attributes"]?["progress_settings"] ?? root?["progress_settings"])?["delta_display_mode"]?.string
            }
        } catch {}
    }

    var context: SessionQuery.Context {
        SessionQuery.Context(goals: goals, activities: activities, groups: groups, timeZone: timeZone)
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
        all = query.apply(sessions, context: context)
        heatmap = query.heatmap(sessions, context: context)
        refreshCards()
        followShown()
    }

    /// Reads whole the sessions the page shows, again when they change or the page moves.
    private func followShown() {
        let ids = all.prefix(shown).compactMap { $0["id"]?.string }
        guard ids != wholeIds else { return }
        wholeIds = ids
        wholeTask?.cancel()
        guard !ids.isEmpty, let mirror = app.account?.mirror else { return }
        wholeTask = Task { [weak self, rootId] in
            do {
                for try await entities in mirror.observe(.init("session", rootId: rootId, ids: Set(ids))) {
                    guard let self else { return }
                    whole = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
                    refreshCards()
                }
            } catch {}
        }
    }

    public var today: String { SessionQuery.today(in: timeZone) }

    /// The pane's subtitle: "10 of 15 sessions · last 90 days".
    public var paneSubtitle: String {
        let noun = { (count: Int) in count == 1 ? "session" : "sessions" }
        let visible = cards.count
        let counted = all.count == 0 || visible >= all.count ? "\(visible) \(noun(visible))" : "\(visible) of \(all.count) \(noun(all.count))"
        return "\(counted) · \(query.describe(today: today))"
    }

    /// The goals the goal filter offers, in tree order with their depth (goalFilterOptions).
    public var goalOptions: [(goal: JSONValue, depth: Int)] {
        guard !goals.isEmpty else { return [] }
        let tree = GoalTree(rootId: rootId, goals: Array(goals.values), levels: app.goalLevels(rootId: rootId))
        return tree.nodes.map { ($0.goal, $0.depth) }
    }

    public func date(_ text: String?) -> String { SessionCardContent.cardDate(text, timeZone: timeZone) }

    public func content(for activity: JSONValue, in card: SessionCardContent) -> ActivityCardContent {
        let definitionId = activity["activity_id"]?.string ?? activity["activity_definition_id"]?.string
        return ActivityCardContent(activity: activity, definition: definitionId.flatMap { activities[$0] }, groups: groups,
                                   stats: card.session["stats"], rootDeltaMode: rootDeltaMode)
    }

    /// DeleteSessionModal's message, counting the notes that go with the session.
    public func deleteMessage(_ card: SessionCardContent) -> String {
        let name = card.name.isEmpty ? "this session" : "\"\(card.name)\""
        let count = card.notesCount
        let notes = count > 0 ? " and its \(count) \(count == 1 ? "note" : "notes")" : ""
        return "Delete \(name)\(notes)? This can't be undone."
    }

    /// Deletes online, as the web does (the session's notes go with it), then pulls the change.
    public func delete(_ card: SessionCardContent) async throws {
        guard let api = app.account?.api else { return }
        _ = try await api.request("DELETE", "\(rootId)/sessions/\(card.id)")
        all.removeAll { $0["id"]?.string == card.id }
        refreshCards()
        if selectedId == card.id { selectedId = nil }
        await app.syncNow()
    }
}
