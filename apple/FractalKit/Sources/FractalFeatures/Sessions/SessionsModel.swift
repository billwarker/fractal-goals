import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The Sessions page with its default query (pages/Sessions.jsx, hooks/useSessionsPageFilters.js): the
/// last 90 days, newest first, ten at a time, from the phone's copy.
@MainActor
@Observable
public final class SessionsModel {
    public let rootId: String
    /// Every session in the query, newest first.
    public private(set) var all: [SessionCardContent] = []
    /// The pages loaded so far: Load More adds ten.
    public private(set) var shown = SessionsModel.pageSize
    public var selectedId: String?
    public private(set) var activities: [String: JSONValue] = [:]
    public private(set) var groups: [JSONValue] = []
    /// The fractal's `progress_settings.delta_display_mode`.
    public private(set) var rootDeltaMode: String?
    public private(set) var loaded = false
    let app: AppModel
    public static let pageSize = 10
    nonisolated static let lookbackDays = 90.0

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
    }

    public var cards: [SessionCardContent] { Array(all.prefix(shown)) }
    public var hasMore: Bool { all.count > shown }
    /// "Load 10 More Sessions", or fewer at the end.
    public var loadMoreLabel: String { "Load \(min(Self.pageSize, all.count - shown)) More Sessions" }
    public var showingLabel: String { "Showing \(cards.count) of \(all.count) sessions" }

    public func loadMore() { shown += Self.pageSize }

    public var timeZone: TimeZone {
        let zone = app.user?["timezone"]?.string ?? app.user?["preferences"]?["timezone"]?.string
        return zone.flatMap(TimeZone.init(identifier:)) ?? .current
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
            for try await sessions in mirror.observe("session", rootId: rootId) {
                all = Self.query(sessions.map(\.data), now: Date())
                loaded = true
            }
        } catch {}
    }

    private func observeActivities() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity", rootId: rootId) {
                activities = Dictionary(entities.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })
            }
        } catch {}
    }

    private func observeGroups() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe("activity_group", rootId: rootId) { groups = entities.map(\.data) }
        } catch {}
    }

    private func observeRoot() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await goals in mirror.observe("goal", rootId: rootId) {
                let root = goals.first { $0.id == rootId }?.data
                rootDeltaMode = (root?["attributes"]?["progress_settings"] ?? root?["progress_settings"])?["delta_display_mode"]?.string
            }
        } catch {}
    }

    /// The default query: started in the last 90 days, newest first.
    nonisolated static func query(_ sessions: [JSONValue], now: Date) -> [SessionCardContent] {
        let since = now.addingTimeInterval(-lookbackDays * 86_400)
        return sessions.map(SessionCardContent.init(session:))
            .filter { card in card.start.flatMap(SessionCardContent.parseDate).map { $0 >= since } ?? true }
            .sorted { left, right in
                let (a, b) = (left.start.flatMap(SessionCardContent.parseDate), right.start.flatMap(SessionCardContent.parseDate))
                return (a ?? .distantPast) > (b ?? .distantPast)
            }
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
        all.removeAll { $0.id == card.id }
        if selectedId == card.id { selectedId = nil }
        await app.syncNow()
    }
}
