import FractalAPI
import FractalDomain
import Foundation
import Observation

/// The Programs page (pages/ProgramCalendarPage.jsx at phone width): a month of the fractal's programs
/// from GET /programs/calendar-feed (its blocks, scheduled days and their states, completed sessions),
/// kept by this phone a month at a time so it reads offline. Day statuses are direct writes on the web
/// too, so they need a connection.
@MainActor
@Observable
public final class ProgramCalendarModel {
    public struct Day: Identifiable, Hashable {
        public let date: String
        public let inMonth: Bool
        public var id: String { date }
        public var number: Int { Int(date.suffix(2)) ?? 0 }
    }

    public let rootId: String
    /// The month shown, as "yyyy-MM-01".
    public private(set) var month: String
    public private(set) var feed: JSONValue?
    public private(set) var stale = false
    public private(set) var failure: String?
    public var selectedDate: String?
    let app: AppModel

    public init(app: AppModel, rootId: String, today: Date = Date()) {
        self.app = app
        self.rootId = rootId
        month = ""
        month = Self.monthStart(of: self.today(from: today))
    }

    public var timeZone: TimeZone {
        let name = app.user?["timezone"]?.string ?? app.user?["preferences"]?["timezone"]?.string
        return name.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    func today(from now: Date = Date()) -> String { Self.dayFormatter(timeZone).string(from: now) }
    public var today: String { today(from: Date()) }

    nonisolated static func dayFormatter(_ zone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    nonisolated static func monthStart(of day: String) -> String { String(day.prefix(8)) + "01" }

    func date(_ day: String) -> Date? { Self.dayFormatter(timeZone).date(from: day) }
    func string(_ date: Date) -> String { Self.dayFormatter(timeZone).string(from: date) }

    public var title: String {
        guard let first = date(month) else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: first)
    }

    /// The month's weeks, Sunday first, with the days of the months either side that fill them.
    public var weeks: [[Day]] {
        guard let first = date(month) else { return [] }
        let weekday = calendar.component(.weekday, from: first) - 1
        guard let start = calendar.date(byAdding: .day, value: -weekday, to: first),
              let count = calendar.range(of: .day, in: .month, for: first)?.count else { return [] }
        // FullCalendar's month view: always six weeks.
        _ = count
        let rows = 6
        return (0..<rows).map { row in
            (0..<7).compactMap { column in
                calendar.date(byAdding: .day, value: row * 7 + column, to: start).map {
                    Day(date: string($0), inMonth: calendar.isDate($0, equalTo: first, toGranularity: .month))
                }
            }
        }
    }

    public func move(by months: Int) {
        guard let first = date(month), let next = calendar.date(byAdding: .month, value: months, to: first) else { return }
        month = string(next)
        Task { await load() }
    }

    public func goToToday() {
        month = Self.monthStart(of: today)
        Task { await load() }
    }

    /// The feed for the weeks on screen (the month's first and last weeks reach into its neighbours).
    public func load() async {
        guard let first = weeks.first?.first?.date, let last = weeks.last?.last?.date else { return }
        let read = CachedRead(app: app, path: "\(rootId)/programs/calendar-feed",
                              query: ["range_start": first, "range_end": last, "timezone": timeZone.identifier])
        await read.load()
        feed = read.value
        stale = read.stale
        failure = read.value == nil ? read.failure : nil
    }

    public var programs: [JSONValue] { feed?["programs"]?.array ?? [] }
    public var blocks: [JSONValue] { feed?["blocks"]?.array ?? [] }

    public func programDays(on day: String) -> [JSONValue] {
        (feed?["program_days"]?.array ?? []).filter { $0["date"]?.string == day }
    }

    public func completedSessions(on day: String) -> [JSONValue] {
        (feed?["completed_session_days"]?.array ?? []).first { $0["date"]?.string == day }?["completed_sessions"]?.array ?? []
    }

    public func program(on day: String) -> JSONValue? {
        programs.first { program in
            let start = String((program["start_date"]?.string ?? "").prefix(10)), end = String((program["end_date"]?.string ?? "").prefix(10))
            return !start.isEmpty && day >= start && (end.isEmpty || day <= end)
        }
    }

    public func block(on day: String) -> JSONValue? {
        blocks.first { day >= ($0["start_date"]?.string ?? "~") && day <= ($0["end_date"]?.string ?? "") }
    }

    /// The labels a day starts: a block's name on its first day, a program's on its first.
    public func labels(on day: String) -> [(text: String, program: Bool)] {
        blocks.filter { $0["start_date"]?.string == day }.map { ($0["name"]?.string ?? "", false) }
            + programs.filter { String(($0["start_date"]?.string ?? "").prefix(10)) == day }.map { ($0["name"]?.string ?? "", true) }
    }

    public enum Status: String, Sendable { case complete, rest, missed, scheduled }

    /// getProgramDayStatusSymbol, for a day that is scheduled or has a status chosen for it.
    nonisolated public static func status(_ day: JSONValue) -> Status? {
        let manual = day["manual_status"]?.string
        guard day["scheduled"]?.bool == true || manual != nil else { return nil }
        if manual == "complete" { return .complete }
        if manual == "rest" { return .rest }
        let state = day["automatic_state"]?.string ?? day["state"]?.string
        if state == "scheduled_met" { return .complete }
        if state == "rest" { return .rest }
        return day["closed"]?.bool == true ? .missed : .scheduled
    }

    public func status(on day: String) -> Status? { programDays(on: day).compactMap(Self.status).first }

    nonisolated public static func statusLabel(_ status: Status?) -> String {
        switch status {
        case .complete: "Complete"
        case .rest: "Rest day"
        case .missed: "Missed"
        case .scheduled: "Scheduled"
        case nil: "Automatic from completed sessions"
        }
    }

    /// buildCompletedSessionEvents, simplified: each completed session once, quick ones as one.
    public func sessionChips(on day: String) -> [(id: String, title: String, color: String?, quick: Bool)] {
        let sessions = completedSessions(on: day)
        let quick = sessions.filter { $0["session_type"]?.string == "quick" }
        var chips = sessions.filter { $0["session_type"]?.string != "quick" }.map {
            ($0["id"]?.string ?? "", $0["template_name"]?.string ?? $0["name"]?.string ?? "", $0["template_color"]?.string, false)
        }
        if let first = quick.first {
            chips.append((first["id"]?.string ?? "", quick.count > 1 ? "Quick Session ×\(quick.count)" : first["name"]?.string ?? "Quick Session",
                          nil, true))
        }
        return chips
    }

    /// PATCH /programs/{id}/day-statuses: "complete", "rest" or "automatic" for these days.
    public func setStatus(_ status: String, on dates: [String], acknowledgeEvidence: Bool = false) async throws {
        guard let programId = dates.first.flatMap(program(on:))?["id"]?.string else { return }
        try await OnlineAction.send(app, "PATCH", "\(rootId)/programs/\(programId)/day-statuses",
                                    body: ["dates": .array(dates.map(JSONValue.string)), "status": .string(status),
                                           "timezone": .string(timeZone.identifier),
                                           "acknowledge_completed_evidence": .bool(acknowledgeEvidence)])
        await load()
    }

    public func weekdayIndex(_ day: String) -> Int { date(day).map { calendar.component(.weekday, from: $0) - 1 } ?? 0 }

    public func longDate(_ day: String) -> String {
        guard let value = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        return formatter.string(from: value)
    }
}
