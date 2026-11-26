import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The Sessions page with its default query (pages/Sessions.jsx, hooks/useSessionsPageFilters.js): the
/// last 90 days, newest first, from the phone's copy.
@MainActor
@Observable
public final class SessionsModel {
    public struct Card: Identifiable, Equatable {
        public let id: String
        public let session: JSONValue

        var data: JSONValue { session["attributes"]?["session_data"] ?? session["session_data"] ?? session["template_data"] ?? [:] }
        public var start: String? { session["session_start"]?.string ?? data["session_start"]?.string ?? session["created_at"]?.string }
        public var name: String { session["name"]?.string ?? data["template_name"]?.string ?? "Untitled Session" }
        public var templateName: String? { data["template_name"]?.string }
        public var completed: Bool { session["completed"]?.bool ?? session["attributes"]?["completed"]?.bool ?? false }
        public var paused: Bool { session["is_paused"]?.bool ?? session["attributes"]?["is_paused"]?.bool ?? false }
        public var duration: String { SessionTime.clock(session["total_duration_seconds"]?.number) }
        public var notesCount: Int { session["notes"]?.array?.count ?? Int(session["notes_count"]?.number ?? 0) }
        public var goals: [JSONValue] { session["session_goals"]?.array ?? [] }

        /// A template's own colour when it has a valid one (getTemplateColor).
        public var templateColor: String {
            let color = (data["template_color"]?.string ?? session["template_color"]?.string ?? "").trimmingCharacters(in: .whitespaces)
            return color.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil ? color : SessionTime.defaultTemplateColor
        }

        public var status: String { paused ? "Paused session" : completed ? "Completed session" : "In-progress session" }
    }

    public let rootId: String
    public private(set) var cards: [Card] = []
    public var selectedId: String?
    let app: AppModel
    static let lookbackDays = 90.0

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
    }

    public func observe() async {
        guard let mirror = app.account?.mirror else { return }
        let since = Date().addingTimeInterval(-Self.lookbackDays * 86_400)
        do {
            for try await sessions in mirror.observe("session", rootId: rootId) {
                cards = sessions.map { Card(id: $0.id, session: $0.data) }
                    .filter { card in card.start.flatMap(Self.date).map { $0 >= since } ?? true }
                    .sorted { ($0.start ?? "") > ($1.start ?? "") }
            }
        } catch {}
    }

    static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// "Nov 25, 9:41 AM" in the user's timezone, as formatDateInTimezone.
    public func startLabel(_ card: Card) -> String {
        guard let date = card.start.flatMap(Self.date) else { return "N/A" }
        let zone = app.user?["timezone"]?.string ?? app.user?["preferences"]?["timezone"]?.string
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()
        style.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        return date.formatted(style)
    }
}
