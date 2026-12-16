import os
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
    public internal(set) var month: String
    public private(set) var feed: JSONValue?
    /// Authoritative program metrics (`GET /{rootId}/programs/{programId}/metrics`), including
    /// consistency, goals completed, current streak, progress, and per-day `chain_role` / `run_length_at_date`.
    public private(set) var metrics: JSONValue?
    /// GET …/plan-occurrences (useProgramPlanOccurrences): each program day with a session template, its dates,
    /// and each date's template plans; nil until loaded.
    public private(set) var planOccurrences: [String: [JSONValue]]?
    public private(set) var stale = false
    public private(set) var failure: String?
    public var selectedDate: String?
    /// Select Days: days picked for a status change together.
    public var selecting = false { didSet { if !selecting { selectedDates = [] } } }
    public var selectedDates: Set<String> = []
    /// Continuous: a year of unbroken weeks centred on the month, instead of one month.
    public var continuous = false { didSet { if continuous != oldValue { Task { await load() } } } }
    /// Calendar or Days.
    public var showingDays = false
    /// The Days view's "Compare two days" toggle (shows a second comparison date column alongside the focused date).
    public var compareDays = false
    /// The Days view's chosen program day.
    public var selectedDayId: String?
    /// The synced programs, for the Days view (their day definitions and templates).
    public private(set) var syncedPrograms: [JSONValue] = []
    private var focused = false
    /// The fractal's session templates and goals, for the program and day forms.
    public private(set) var templates: [JSONValue] = []
    public private(set) var goals: [JSONValue] = []
    public private(set) var activities: [JSONValue] = []
    public private(set) var circuits: [JSONValue] = []
    /// The top row's month in continuous mode, for the title.
    public var visibleMonth: String?
    let app: AppModel

    /// The program a link opened the page with: the calendar starts at its month (or today's, while it runs).
    public let focusProgramId: String?

    public init(app: AppModel, rootId: String, focusProgramId: String? = nil, today: Date = Date()) {
        self.app = app
        self.rootId = rootId
        self.focusProgramId = focusProgramId
        month = ""
        month = Self.monthStart(of: self.today(from: today))
    }

    public var timeZone: TimeZone {
        app.timeZone
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    func today(from now: Date = Date()) -> String { Self.dayFormatter(timeZone).string(from: now) }
    public var today: String { today(from: Date()) }

    /// "yyyy-MM-dd" in `zone`, made once per zone: the calendar converts every day it draws.
    nonisolated static func dayFormatter(_ zone: TimeZone) -> DateFormatter {
        dayFormatters.withLock { made in
            if let formatter = made[zone.identifier] { return formatter }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = "yyyy-MM-dd"
            made[zone.identifier] = formatter
            return formatter
        }
    }
    private nonisolated(unsafe) static let dayFormatters = OSAllocatedUnfairLock<[String: DateFormatter]>(initialState: [:])

    nonisolated static func monthStart(of day: String) -> String { String(day.prefix(8)) + "01" }

    func date(_ day: String) -> Date? { Self.dayFormatter(timeZone).date(from: day) }
    func string(_ date: Date) -> String { Self.dayFormatter(timeZone).string(from: date) }

    public var title: String {
        guard let first = date(continuous ? visibleMonth ?? month : month) else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: first)
    }

    /// The month's weeks, Sunday first, with the days of the months either side that fill them; in
    /// continuous mode, getContinuousWindow's 52 weeks, 26 either side of the month's first week.
    public var weeks: [[Day]] {
        guard let first = date(month) else { return [] }
        if continuous {
            let weekday = calendar.component(.weekday, from: first) - 1
            guard let start = calendar.date(byAdding: .day, value: -weekday - 26 * 7, to: first) else { return [] }
            return (0..<52).map { row in
                (0..<7).compactMap { column in
                    calendar.date(byAdding: .day, value: row * 7 + column, to: start).map { Day(date: string($0), inMonth: true) }
                }
            }
        }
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

    /// The row the continuous view opens at: the month's first week.
    public var anchorRow: Int { 26 }

    /// getWeekRowMonth: the month a week belongs to is its Thursday's.
    public func month(ofRow week: [Day]) -> String { Self.monthStart(of: week.count > 4 ? week[4].date : week.first?.date ?? month) }

    public func move(by months: Int) {
        guard let first = date(month), let next = calendar.date(byAdding: .month, value: months, to: first) else { return }
        month = string(next)
        Task { await load() }
    }

    /// GET /activity-tags: the tag catalog, for an activity condition's tags.
    public func makeTagCatalog() -> CachedRead { CachedRead(app: app, path: "\(rootId)/activity-tags") }

    /// Shows the month a date is in.
    public func goTo(_ day: String) {
        guard !day.isEmpty else { return }
        month = Self.monthStart(of: day)
        Task { await load() }
    }

    /// The program every picked day falls in, if they share one (Add Block from a selection).
    public var selectedProgramId: String? {
        let ids = Set(selectedDates.compactMap { program(on: $0)?["id"]?.string })
        return ids.count == 1 && selectedDates.allSatisfy({ program(on: $0) != nil }) ? ids.first : nil
    }

    public func goToToday() {
        month = Self.monthStart(of: today)
        Task { await load() }
    }

    /// The feed for the weeks on screen, a calendar month per request as the web asks for it (the feed
    /// takes at most 62 days), merged.
    public func load() async {
        guard let first = weeks.first?.first?.date, let last = weeks.last?.last?.date,
              var cursor = date(Self.monthStart(of: first)) else { return }
        var months: [(String, String)] = []
        while string(cursor) <= last {
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor),
                  let end = calendar.date(byAdding: .day, value: -1, to: next) else { break }
            months.append((string(cursor), string(end)))
            cursor = next
        }
        let zone = timeZone.identifier
        let reads = months.map { CachedRead(app: app, path: "\(rootId)/programs/calendar-feed",
                                            query: ["range_start": $0.0, "range_end": $0.1, "timezone": zone]) }
        await withTaskGroup(of: Void.self) { group in
            for read in reads { group.addTask { await read.load() } }
        }
        let values = reads.compactMap(\.value)
        feed = values.isEmpty ? nil : Self.merge(values)
        stale = reads.contains(where: \.stale)
        failure = values.isEmpty ? reads.compactMap(\.failure).first : nil
        await loadMetrics()
        await loadPlanOccurrences()
    }

    public func loadPlanOccurrences() async {
        guard let programId = displayProgram?["id"]?.string else { planOccurrences = nil; return }
        let read = CachedRead(app: app, path: "\(rootId)/programs/\(programId)/plan-occurrences",
                              query: ["timezone": timeZone.identifier])
        await read.load()
        guard let days = read.value?["days"]?.array else { return }
        planOccurrences = Dictionary(days.compactMap { entry in entry["day_id"]?.string.map { ($0, entry["dates"]?.array ?? []) } },
                                     uniquingKeysWith: { first, _ in first })
    }

    /// The dates plan-occurrences gives a day (none for a day without a session template), once loaded.
    public func occurrenceDates(of dayId: String) -> [String]? {
        planOccurrences.map { ($0[dayId] ?? []).compactMap { $0["date"]?.string } }
    }

    /// hasStoredPlan: a template on this date has a stored (not just seeded) plan.
    public func isPlanned(dayId: String, on date: String) -> Bool {
        let occurrence = planOccurrences?[dayId]?.first { $0["date"]?.string == date }
        return (occurrence?["templates"]?.array ?? []).contains { ["planned", "executed"].contains($0["state"]?.string ?? "") }
    }

    public func loadMetrics() async {
        guard let programId = displayProgram?["id"]?.string else { metrics = nil; return }
        let read = CachedRead(app: app, path: "\(rootId)/programs/\(programId)/metrics",
                              query: ["timezone": timeZone.identifier])
        await read.load()
        if let value = read.value { metrics = value }
    }

    public struct StreakLink: Equatable, Sendable {
        public let role: String
        public let runLength: Int
    }

    /// Streak decoration for a calendar cell (`chain_role` & `run_length_at_date` from program metrics).
    public func streakLink(on date: String) -> StreakLink? {
        guard let days = metrics?["days"]?.array,
              let entry = days.first(where: { $0["date"]?.string == date }),
              let role = entry["chain_role"]?.string,
              role != "none", role != "single" else { return nil }
        let run = Int(entry["run_length_at_date"]?.number ?? 0)
        return StreakLink(role: role, runLength: run)
    }

    public struct ProgramGoalRow: Identifiable, Hashable {
        public let id: String
        public let goal: JSONValue
        public let depth: Int
        public let parentId: String?
    }

    /// The program's attached goals and their descendants in tree order, for the sidebar Goals tab.
    public func programGoalRows(includeCompleted: Bool) -> [ProgramGoalRow] {
        guard let program = displayProgram else { return [] }
        let attachedIds = Set(ProgramScope.goalIds(program))
        let byId = Dictionary(uniqueKeysWithValues: goals.compactMap { g in g["id"]?.string.map { ($0, g) } })
        var childrenMap: [String: [JSONValue]] = [:]
        for g in goals {
            if let pid = g["attributes"]?["parent_id"]?.string ?? g["parent_id"]?.string {
                childrenMap[pid, default: []].append(g)
            }
        }
        func sortKey(_ g: JSONValue) -> (Double, String) {
            (g["attributes"]?["sort_order"]?.number ?? 0, g["name"]?.string ?? "")
        }
        // Top-level roots in this program: attached goals whose ancestor is not also attached.
        let attachedGoals: [JSONValue] = attachedIds.compactMap { byId[$0] }
        let roots = attachedGoals.filter { g in
            var cur = g["attributes"]?["parent_id"]?.string ?? g["parent_id"]?.string
            while let p = cur {
                if attachedIds.contains(p) { return false }
                cur = byId[p]?["attributes"]?["parent_id"]?.string ?? byId[p]?["parent_id"]?.string
            }
            return true
        }.sorted { sortKey($0) < sortKey($1) }

        var rows: [ProgramGoalRow] = []
        var seen = Set<String>()
        func visit(_ goal: JSONValue, depth: Int, parentId: String?) {
            guard let id = goal["id"]?.string, seen.insert(id).inserted else { return }
            let done = goal["completed"]?.bool ?? false
            if !includeCompleted && done { return }
            rows.append(ProgramGoalRow(id: id, goal: goal, depth: depth, parentId: parentId))
            let kids = (childrenMap[id] ?? []).sorted { sortKey($0) < sortKey($1) }
            for kid in kids { visit(kid, depth: depth + 1, parentId: id) }
        }
        for root in roots { visit(root, depth: 0, parentId: nil) }
        return rows
    }

    /// Month chunks as one feed: programs and blocks once each, days and sessions together.
    nonisolated static func merge(_ chunks: [JSONValue]) -> JSONValue {
        func unique(_ key: String) -> JSONValue {
            var seen = Set<String>()
            return .array(chunks.flatMap { $0[key]?.array ?? [] }.filter { seen.insert($0["id"]?.string ?? UUID().uuidString).inserted })
        }
        let all = { (key: String) in JSONValue.array(chunks.flatMap { $0[key]?.array ?? [] }) }
        return ["programs": unique("programs"), "blocks": unique("blocks"), "periods": unique("periods"),
                "program_days": all("program_days"), "completed_session_days": all("completed_session_days"),
                "date_notes": all("date_notes")]
    }

    public var programs: [JSONValue] { feed?["programs"]?.array ?? [] }

    /// Moves to the linked program's month once its record is known (unless it's running today).
    func focusLinkedProgram() {
        guard let id = focusProgramId, !focused, let program = syncedPrograms.first(where: { $0["id"]?.string == id }) else { return }
        focused = true
        let start = String((program["start_date"]?.string ?? "").prefix(10)), end = String((program["end_date"]?.string ?? "").prefix(10))
        if !start.isEmpty, !(start <= today && (end.isEmpty || end >= today)) { goTo(start) }
    }

    public func observePrograms() async {
        async let programs: Void = observe("program") { self.syncedPrograms = $0; self.focusLinkedProgram() }
        async let templates: Void = observe("template") { self.templates = $0 }
        async let goals: Void = observe("goal") { self.goals = $0 }
        async let activities: Void = observe("activity") { self.activities = $0 }
        async let circuitsLoad: Void = loadCircuits()
        _ = await (programs, templates, goals, activities, circuitsLoad)
    }

    public func loadCircuits() async {
        let read = CachedRead(app: app, path: "\(rootId)/circuits")
        await read.load()
        if let rows = read.value?.array ?? read.value?["circuits"]?.array {
            circuits = rows
        }
    }

    public struct DayWeekBucket: Identifiable, Hashable, Sendable {
        public let index: Int
        public let start: String
        public let end: String
        public let dates: [String]
        public var id: Int { index }
    }

    public struct DayBlockBucket: Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let color: String?
        public let start: String
        public let end: String
        public let dates: [String]
        public let weeks: [DayWeekBucket]
    }

    /// buildDayBuckets: groups a program day's occurrence dates into program blocks (and weeks) plus outside-blocks.
    public func dayBuckets(dates: [String]) -> (blocks: [DayBlockBucket], outside: [String]) {
        let rawBlocks = (displayProgram?["blocks"]?.array ?? [])
            .filter { !($0["start_date"]?.string ?? "").isEmpty && !($0["end_date"]?.string ?? "").isEmpty }
            .sorted { String(($0["start_date"]?.string ?? "").prefix(10)) < String(($1["start_date"]?.string ?? "").prefix(10)) }
        var covered = Set<String>()
        var result: [DayBlockBucket] = []
        for raw in rawBlocks {
            let start = String((raw["start_date"]?.string ?? "").prefix(10))
            let end = String((raw["end_date"]?.string ?? "").prefix(10))
            let inBlock = dates.filter { $0 >= start && $0 <= end }
            for d in inBlock { covered.insert(d) }
            var weeks: [DayWeekBucket] = []
            if let startDate = date(start), let endDate = date(end) {
                var cursor = startDate
                var idx = 1
                while cursor <= endDate {
                    let weekStart = string(cursor)
                    let nextCursor = calendar.date(byAdding: .day, value: 7, to: cursor) ?? endDate
                    let rawWeekEnd = calendar.date(byAdding: .day, value: 6, to: cursor) ?? endDate
                    let weekEnd = string(min(rawWeekEnd, endDate))
                    let inWeek = inBlock.filter { $0 >= weekStart && $0 <= weekEnd }
                    weeks.append(DayWeekBucket(index: idx, start: weekStart, end: weekEnd, dates: inWeek))
                    if rawWeekEnd >= endDate { break }
                    cursor = nextCursor
                    idx += 1
                }
            }
            result.append(DayBlockBucket(
                id: raw["id"]?.string ?? start,
                name: raw["name"]?.string ?? "Block",
                color: raw["color"]?.string,
                start: start,
                end: end,
                dates: inBlock,
                weeks: weeks
            ))
        }
        let outside = dates.filter { !covered.contains($0) }
        return (result, outside)
    }

    private func observe(_ type: String, _ apply: @escaping @MainActor ([JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(type, rootId: rootId) { apply(entities.map(\.data)) }
        } catch {}
    }

    /// The program the Days view plans and Options acts on: a linked one, else the one running today,
    /// else the next, else the latest.
    public var displayProgram: JSONValue? {
        if let id = focusProgramId, let linked = syncedPrograms.first(where: { $0["id"]?.string == id }) { return linked }
        let day = { (program: JSONValue, key: String) in String((program[key]?.string ?? "").prefix(10)) }
        let sorted = syncedPrograms.sorted { day($0, "start_date") < day($1, "start_date") }
        return sorted.first { day($0, "start_date") <= today && (day($0, "end_date").isEmpty || day($0, "end_date") >= today) }
            ?? sorted.first { day($0, "start_date") > today } ?? sorted.last
    }

    public var programDayDefinitions: [JSONValue] {
        (displayProgram?["days"]?.array ?? []).sorted { ($0["day_number"]?.number ?? 0) < ($1["day_number"]?.number ?? 0) }
    }

    nonisolated public static func isPlannable(_ day: JSONValue) -> Bool { !(day["templates"]?.array ?? []).isEmpty }

    /// A program day's dates: its own, and its weekdays across the program.
    public func dates(of day: JSONValue) -> [String] {
        var dates = Set(day["scheduled_dates"]?.array?.compactMap(\.string) ?? [])
        let weekdays = Set((day["day_of_week"]?.array ?? []).compactMap { $0.number.map(Int.init) ?? $0.string.flatMap(Self.weekdayNumber) })
        if !weekdays.isEmpty, let program = displayProgram,
           let start = date(String((program["start_date"]?.string ?? "").prefix(10))),
           let end = date(String((program["end_date"]?.string ?? "").prefix(10))) {
            var cursor = start
            while cursor <= end {
                if weekdays.contains(calendar.component(.weekday, from: cursor) - 1) { dates.insert(string(cursor)) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
            }
        }
        let excluded = Set(day["excluded_dates"]?.array?.compactMap(\.string) ?? [])
        return dates.subtracting(excluded).sorted()
    }

    nonisolated static func weekdayNumber(_ name: String) -> Int? {
        ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"].firstIndex { $0.hasPrefix(name.lowercased().prefix(3)) }
    }

    /// pickDefaultDayId: the plannable day whose next date comes first, else the first plannable, else the first.
    public var defaultDayId: String? {
        let days = programDayDefinitions
        let plannable = days.filter(Self.isPlannable)
        let upcoming = plannable.compactMap { day in dates(of: day).first { $0 >= today }.map { (day, $0) } }.min { $0.1 < $1.1 }?.0
        return (upcoming ?? plannable.first ?? days.first)?["id"]?.string
    }

    public var selectedDay: JSONValue? {
        let id = selectedDayId ?? defaultDayId
        return programDayDefinitions.first { $0["id"]?.string == id }
    }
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

    static let programColors = ["#3A86FF", "#06A77D", "#FFBE0B", "#EF476F", "#7B5CFF", "#4ECDC4"]

    /// getProgramColor and the cell's background: its block's colour, else its program's.
    public func cellColor(on day: String) -> String? {
        guard let program = program(on: day) else { return nil }
        if let color = block(on: day)?["color"]?.string { return color }
        if let color = program["color"]?.string { return color }
        let id = program["id"]?.string
        if let color = blocks.first(where: { $0["program_id"]?.string == id && $0["color"]?.string != nil })?["color"]?.string { return color }
        let index = programs.firstIndex { $0["id"]?.string == id } ?? 0
        return Self.programColors[index % Self.programColors.count]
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

    public func shortDate(_ day: String) -> String {
        guard let value = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: value)
    }

    public func shortMonth(_ day: String) -> String {
        guard let value = date(day) else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM"
        return formatter.string(from: value)
    }

    public func toggle(_ day: String) {
        if selectedDates.contains(day) { selectedDates.remove(day) } else { selectedDates.insert(day) }
    }

    /// The picked days a status can apply to: the scheduled ones.
    public var scheduledSelection: [String] {
        selectedDates.filter { programDays(on: $0).contains { $0["scheduled"]?.bool == true } }.sorted()
    }

    /// formatProgramCalendarSelection: "Nov 3 – Nov 9" for a run of days, else "4 selected days".
    public var selectionLabel: String? {
        let sorted = selectedDates.sorted()
        guard let first = sorted.first, let last = sorted.last else { return nil }
        let contiguous = zip(sorted, sorted.dropFirst()).allSatisfy { pair in
            guard let a = self.date(pair.0), let b = self.date(pair.1) else { return false }
            return self.calendar.dateComponents([.day], from: a, to: b).day == 1
        }
        guard contiguous else { return "\(sorted.count) selected days" }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d"
        let text = { (day: String) in self.date(day).map(formatter.string(from:)) ?? day }
        return first == last ? text(first) : "\(text(first)) – \(text(last))"
    }

    /// The bulk bar: one status for every picked scheduled day, sent per program.
    public func applyToSelection(_ status: String) async throws {
        let byProgram = Dictionary(grouping: scheduledSelection) { program(on: $0)?["id"]?.string ?? "" }
        for (programId, dates) in byProgram where !programId.isEmpty {
            try await OnlineAction.send(app, "PATCH", "\(rootId)/programs/\(programId)/day-statuses",
                                        body: ["dates": .array(dates.map(JSONValue.string)), "status": .string(status),
                                               "timezone": .string(timeZone.identifier), "acknowledge_completed_evidence": false])
        }
        selecting = false
        await load()
    }

    public func weekdayIndex(_ day: String) -> Int { date(day).map { calendar.component(.weekday, from: $0) - 1 } ?? 0 }

    /// scheduleSummary's next date: "today", or "Fri, Dec 11".
    public func nextDate(_ day: String) -> String {
        if day == today { return "today" }
        guard let value = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: value)
    }

    /// formatLiteralDate with a long weekday: "Thursday, Dec 10, 2026".
    public func weekdayDate(_ day: String) -> String {
        guard let value = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, MMM d, yyyy"
        return formatter.string(from: value)
    }

    public func longDate(_ day: String) -> String {
        guard let value = date(day) else { return day }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        return formatter.string(from: value)
    }

    /// ProgramDaysNavigator scheduleSummary: e.g. "Mon · +1 date · Next Mon, Dec 7".
    public func dayScheduleSummary(_ day: JSONValue, dates: [String]) -> String {
        let weekdays = (day["weekdays"]?.array ?? day["day_of_week"]?.array ?? [])
            .compactMap(\.string)
            .map { String($0.prefix(3)) }
        let explicitDates = (day["dates"]?.array ?? day["scheduled_dates"]?.array ?? []).compactMap(\.string)
        var parts: [String] = []
        if !weekdays.isEmpty {
            parts.append(weekdays.joined(separator: ", "))
            if !explicitDates.isEmpty {
                parts.append("+\(explicitDates.count) \(explicitDates.count == 1 ? "date" : "dates")")
            }
        } else if !explicitDates.isEmpty {
            parts.append("\(explicitDates.count) \(explicitDates.count == 1 ? "date" : "dates")")
        }
        let schedule = parts.isEmpty ? "Not scheduled" : parts.joined(separator: " · ")
        guard let next = dates.first(where: { $0 >= today }) else { return schedule }
        let nextLabel: String
        if next == today {
            nextLabel = "today"
        } else if date(next) != nil {
            nextLabel = nextDate(next)
        } else {
            nextLabel = next
        }
        return "\(schedule) · Next \(nextLabel)"
    }
}
