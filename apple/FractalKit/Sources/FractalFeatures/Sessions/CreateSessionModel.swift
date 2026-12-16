import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// pages/CreateSession.jsx: start a session from a program day or a template, or log a quick session.
/// Templates, programs, activities, goals and sessions come from this phone's copy; today's program days,
/// circuits and tags from the server (kept for offline). Starting online creates the session on the server;
/// offline, it's started here and queued (sessionStart.js). A quick session is always queued.
@MainActor
@Observable
public final class CreateSessionModel {
    public enum Source: String, Sendable, CaseIterable { case program, template, quick }

    public let rootId: String
    public var chosenSource: Source?
    public var chosenProgramId: String?
    public private(set) var selectedTemplate: JSONValue?
    public private(set) var selectedDay: JSONValue?
    public private(set) var selectedDaySession: JSONValue?
    public var goalIds: [String] = []
    public var quick = QuickDraft()
    public private(set) var working = false
    public private(set) var templatesStored: [JSONValue] = []
    public private(set) var programs: [JSONValue] = []
    public private(set) var activities: [JSONValue] = []
    public private(set) var groups: [JSONValue] = []
    public private(set) var goals: [JSONValue] = []
    /// The latest quick sessions (recentQuick's window).
    public private(set) var sessions: [JSONValue] = []
    public private(set) var openSessions: [JSONValue] = []
    static let quickWindow = 30
    public private(set) var loaded = false
    private var templatesSeen = false
    private var programsSeen = false
    public let serverTemplates: CachedRead
    public let dayOptions: CachedRead
    public let circuits: CachedRead
    public let tags: CachedRead
    public var initialActivityIds: [String] = []
    private var appliedInitialActivities = false
    let app: AppModel

    public init(app: AppModel, rootId: String, source: Source? = nil, initialActivityIds: [String] = []) {
        self.app = app
        self.rootId = rootId
        self.initialActivityIds = initialActivityIds
        chosenSource = source ?? (initialActivityIds.isEmpty ? nil : .quick)
        serverTemplates = CachedRead(app: app, path: "\(rootId)/session-templates")
        let today = Self.day(Date(), app.timeZone)
        dayOptions = CachedRead(app: app, path: "\(rootId)/programs/day-options", query: ["date": today, "timezone": app.timeZone.identifier])
        circuits = CachedRead(app: app, path: "\(rootId)/circuits")
        tags = CachedRead(app: app, path: "\(rootId)/activity-tags", query: ["include_archived": "true"])
    }

    nonisolated static func day(_ date: Date, _ zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public var today: String { Self.day(Date(), app.timeZone) }
    public var isOnline: Bool { app.isOnline }

    public func observe() async {
        async let reads: Void = refresh()
        async let templates: Void = observe("template") { self.templatesStored = $0; self.templatesSeen = true }
        async let programs: Void = observe("program") { self.programs = $0; self.programsSeen = true }
        async let activities: Void = observe("activity") {
            self.activities = $0.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }
            if !self.appliedInitialActivities, !self.initialActivityIds.isEmpty, !self.activities.isEmpty {
                self.appliedInitialActivities = true
                let defs = self.initialActivityIds.compactMap { id in
                    self.activities.first(where: { $0["id"]?.string == id }).map { (definition: $0, previous: JSONValue?.none) }
                }
                if !defs.isEmpty { self.quick.add(defs) }
            }
        }
        async let groups: Void = observe("activity_group") { self.groups = $0 }
        async let goals: Void = observe("goal") { self.goals = $0 }
        async let sessions: Void = observeSessions()
        _ = await (reads, templates, programs, activities, groups, goals, sessions)
    }

    private func observe(_ type: String, _ assign: @escaping @MainActor ([JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { assign([]); return }
        do {
            for try await entities in mirror.observe(type, rootId: rootId) { assign(entities.map(\.data)) }
        } catch {}
    }

    public func refresh() async {
        async let templates: Void = serverTemplates.load()
        async let days: Void = dayOptions.load()
        async let circuits: Void = circuits.load()
        async let tags: Void = tags.load()
        _ = await (templates, days, circuits, tags)
    }

    // MARK: What's on offer

    /// A session still running, which Create Session opens instead (it redirects on the web).
    public var activeSession: JSONValue? { openSessions.first(where: Self.isRunning) }

    /// The open sessions (as summaries), and the latest quick ones whole (to repeat their activities):
    /// never every session with its activities.
    private func observeSessions() async {
        async let open: Void = observeOpenSessions()
        async let quick: Void = observeQuickSessions()
        _ = await (open, quick)
    }

    private func observeOpenSessions() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(.init("session", rootId: rootId, open: true, summaries: true)) {
                openSessions = entities.map(\.data)
                loaded = true
            }
        } catch {}
    }

    private func observeQuickSessions() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(.init("session", rootId: rootId, kind: "quick", newestFirst: true,
                                                           limit: Self.quickWindow)) {
                sessions = entities.map(\.data)
            }
        } catch {}
    }

    /// Whether a session is still running: not completed, ended or deleted, and not a quick session.
    nonisolated public static func isRunning(_ session: JSONValue) -> Bool {
        session["completed"]?.bool != true && session["session_end"]?.string == nil && session["deleted_at"]?.string == nil
            && session["session_type"]?.string != "quick"
    }

    /// The fractal's templates with the server's stats, most recently used first; archived ones a running
    /// program doesn't use are left out (TemplatePicker).
    public var templates: [JSONValue] {
        let stats = Dictionary((serverTemplates.value?.array ?? []).compactMap { t in t["id"]?.string.map { ($0, t) } },
                               uniquingKeysWith: { first, _ in first })
        let merged = templatesStored.filter { $0["deleted_at"]?.string == nil }.map { template -> JSONValue in
            guard let id = template["id"]?.string, let extra = stats[id], var object = template.object else { return template }
            for key in ["stats", "is_used_in_active_program"] { object[key] = extra[key] ?? object[key] }
            return .object(object)
        }
        return TemplatesModel.sorted(merged, by: "recentlyUsed")
            .filter { $0["is_archived"]?.bool != true || $0["is_used_in_active_program"]?.bool == true }
    }

    /// Today's program days (dedupeProgramDays), by program, with active programs that have none today.
    public var programDays: [JSONValue] {
        var seen = Set<String>()
        return (dayOptions.value?.array ?? []).filter { seen.insert($0["day_id"]?.string ?? UUID().uuidString).inserted }
    }

    /// getActivePrograms: running today.
    public var activePrograms: [JSONValue] {
        programs.filter { program in
            let start = String((program["start_date"]?.string ?? "").prefix(10)), end = String((program["end_date"]?.string ?? "").prefix(10))
            return program["is_active"]?.bool != false && program["deleted_at"]?.string == nil
                && (start.isEmpty || start <= today) && (end.isEmpty || end >= today)
        }
    }

    public var programIds: [String] {
        var ids = programDays.compactMap { $0["program_id"]?.string }
        for program in activePrograms { if let id = program["id"]?.string, !ids.contains(id) { ids.append(id) } }
        return ids
    }

    public func programName(_ id: String) -> String {
        programDays.first { $0["program_id"]?.string == id }?["program_name"]?.string
            ?? programs.first { $0["id"]?.string == id }?["name"]?.string ?? "Program"
    }

    /// Templates, programs and today's program days have all arrived (useCreateSessionPageData's `loading`
    /// over): until then the page waits, as the web does, so a default worked out from half the data can't
    /// show one source and then another.
    public var sourcesLoaded: Bool {
        templatesSeen && programsSeen && (dayOptions.value != nil || dayOptions.settled)
    }

    /// The source shown when none was chosen (CreateSession's defaultSessionSource).
    public var defaultSource: Source? {
        let ids = programIds
        if ids.count == 1 && templates.isEmpty { return .program }
        if !templates.isEmpty && (ids.isEmpty || (ids.count == 1 && programDays.isEmpty)) { return .template }
        if ids.isEmpty && templates.isEmpty { return .quick }
        return nil
    }

    public var source: Source? { chosenSource ?? defaultSource }
    public var programId: String? { chosenProgramId ?? (programIds.count == 1 ? programIds.first : nil) }
    public var daysForProgram: [JSONValue] { programDays.filter { $0["program_id"]?.string == programId } }

    // MARK: Choosing

    public func choose(source: Source) {
        clearSelection()
        chosenSource = source
    }

    public func choose(program id: String) {
        clearSelection()
        chosenProgramId = id
        chosenSource = .program
    }

    public func choose(template: JSONValue) {
        clearSelection()
        selectedTemplate = template
    }

    /// A program day; with one session, that session is chosen too.
    public func choose(day: JSONValue) {
        selectedTemplate = nil
        selectedDaySession = nil
        selectedDay = day
        if let sessions = day["sessions"]?.array, sessions.count == 1 { choose(daySession: sessions[0]) }
    }

    public func choose(daySession: JSONValue) {
        selectedDaySession = daySession
        selectedTemplate = Self.template(fromDaySession: daySession)
    }

    func clearSelection() {
        selectedTemplate = nil
        selectedDay = nil
        selectedDaySession = nil
    }

    /// programSessionToTemplate.
    public nonisolated static func template(fromDaySession session: JSONValue) -> JSONValue {
        ["id": session["template_id"] ?? .null, "name": session["template_name"] ?? "", "description": session["template_description"] ?? "",
         "template_data": session["template_data"] ?? .null,
         "template_color": session["template_color"].nonNull ?? session["template_data"]?["template_color"] ?? .null]
    }

    /// The program day as the session's program context.
    public var programContext: JSONValue? {
        guard let day = selectedDay else { return nil }
        var context: [String: JSONValue] = ["program_id": day["program_id"] ?? .null, "program_name": day["program_name"] ?? .null,
                                            "program_color": day["program_color"] ?? .null]
        if let block = day["block_id"], !block.isNull {
            context["block_id"] = block
            context["block_name"] = day["block_name"] ?? .null
            context["block_color"] = day["block_color"] ?? .null
        }
        if let dayId = day["day_id"], !dayId.isNull {
            context["day_id"] = dayId
            context["day_name"] = day["day_name"] ?? .null
            context["day_number"] = day["day_number"] ?? .null
            context["day_date"] = .string(day["date"]?.string ?? today)
        }
        return .object(context)
    }

    // MARK: Session payload (utils/createSessionPayload.js)

    /// extractActivityId.
    nonisolated static func activityId(_ item: JSONValue) -> String? {
        if let id = item.string { return id }
        for key in ["activity_id", "activity_definition_id", "activityId", "activityDefinitionId", "definition_id", "id"] {
            if let id = item[key]?.string { return id }
        }
        return item["activity"]?["id"]?.string ?? item["activity"]?["activity_id"]?.string ?? item["activity"]?["activity_definition_id"]?.string
    }

    /// normalizeSection: the template's items as the server reads them.
    nonisolated static func section(_ section: JSONValue) -> JSONValue {
        var fields = section.object ?? [:]
        let items = (fields["items"] ?? fields["activities"] ?? fields["exercises"])?.array ?? []
        fields.removeValue(forKey: "activities")
        fields.removeValue(forKey: "exercises")
        fields["items"] = .array(items.compactMap { item -> JSONValue? in
            if item["type"]?.string == "circuit", let circuit = item["circuit_definition_id"], !circuit.isNull {
                var row: [String: JSONValue] = ["type": "circuit", "circuit_definition_id": circuit]
                if let key = item["item_key"]?.string { row["item_key"] = .string(key) }
                return .object(row)
            }
            guard let id = activityId(item) else { return nil }
            var row: [String: JSONValue] = ["type": "activity", "name": .string(item["name"]?.string ?? "Activity"),
                                            "activity_definition_id": .string(id)]
            if let key = item["item_key"]?.string { row["item_key"] = .string(key) }
            return .object(row)
        })
        // `estimated || duration`: a section with neither sends no estimate.
        let positive = { (value: JSONValue?) -> JSONValue? in value.nonNull.flatMap { $0.number == 0 ? Optional<JSONValue>.none : $0 } }
        let estimate = positive(fields["estimated_duration_minutes"]) ?? positive(fields["duration_minutes"])
        fields["estimated_duration_minutes"] = estimate
        return .object(fields)
    }

    /// buildTemplateSessionPayload.
    public nonisolated static func payload(template: JSONValue, programContext: JSONValue?, goalIds: [String], start: String) -> JSONValue {
        let color = template["template_color"].nonNull ?? template["template_data"]?["template_color"] ?? .null
        let minutes = template["template_data"]?["total_duration_minutes"] ?? 0
        return [
            "name": template["name"] ?? "", "description": template["description"] ?? "", "template_id": template["id"] ?? .null,
            "duration_minutes": minutes.isNull ? 0 : minutes, "session_start": .string(start),
            "session_data": [
                "template_id": template["id"] ?? .null, "template_name": template["name"] ?? .null, "template_color": color,
                "program_context": programContext ?? .null,
                "sections": .array((template["template_data"]?["sections"]?.array ?? []).map(section)),
                "total_duration_minutes": minutes.isNull ? 0 : minutes,
            ],
            "goal_ids": .array(goalIds.map(JSONValue.string)),
        ]
    }

    /// Starts the chosen template on this phone, queued to the server (sent at once when online), and returns the
    /// new session's id at once, so it opens without waiting for the server or a sync. Only when the template
    /// needs something this phone hasn't kept does it ask the server, which needs a connection.
    public func start() async throws -> String? {
        guard let template = selectedTemplate else { return nil }
        working = true
        defer { working = false }
        let payload = Self.payload(template: template, programContext: programContext, goalIds: goalIds, start: SessionOps.now())
        let definitions = Dictionary(activities.compactMap { a in a["id"]?.string.map { ($0, a) } }, uniquingKeysWith: { first, _ in first })
        let circuitList = circuits.value?.array ?? []
        let circuitsById = Dictionary(circuitList.compactMap { c in c["id"]?.string.map { ($0, c) } }, uniquingKeysWith: { first, _ in first })
        let tagsById = Dictionary((tags.value?["tags"]?.array ?? []).compactMap { t in t["id"]?.string.map { ($0, t) } },
                                  uniquingKeysWith: { first, _ in first })
        let groupNames = Dictionary(groups.compactMap { g in g["id"]?.string.map { ($0, g["name"]?.string ?? "") } },
                                    uniquingKeysWith: { first, _ in first })
        let fullTemplate = templatesStored.first { $0["id"] == template["id"] } ?? template
        if let op = SessionStart.offline(rootId: rootId, template: fullTemplate, payload: payload, definitions: definitions,
                                         circuits: circuitsById, tags: tagsById, groupNames: groupNames) {
            _ = try await app.submit(op)
            return op.creates.first
        }
        guard app.isOnline else {
            throw OnlineAction.Failure(message: "Part of this template hasn’t been opened on this device, so it needs a connection.", offline: true)
        }
        let created = try await OnlineAction.send(app, "POST", "\(rootId)/sessions", body: payload)
        return created?["id"]?.string ?? created?["session"]?["id"]?.string
    }

    // MARK: Quick sessions (utils/createSessionQuickDraft.js)

    /// recentQuickSessions: the latest quick session for each distinct set of activities, newest first.
    public var recentQuick: [JSONValue] {
        let quick = sessions.filter { $0["session_type"]?.string == "quick" && $0["deleted_at"]?.string == nil }
            .sorted { ($0["session_start"]?.string ?? "") > ($1["session_start"]?.string ?? "") }
        return QuickDraft.distinct(Array(quick.prefix(Self.quickWindow)), limit: 5)
    }

    public func completeQuick() async throws {
        guard !quick.items.isEmpty else { return }
        working = true
        defer { working = false }
        let known = Set(activities.compactMap { $0["id"]?.string })
        var logged = quick
        logged.items = logged.items.filter { known.contains($0.activityId) }
        let names = Dictionary(activities.compactMap { a in a["id"]?.string.map { ($0, a["name"]?.string ?? "Activity") } },
                               uniquingKeysWith: { first, _ in first })
        _ = try await app.submit(SessionStart.quickComplete(rootId: rootId, payload: logged.payload, names: names))
        quick = QuickDraft()
    }

    /// Repeats a past quick session's activities with last time's values showing. Returns how many were left out.
    public func repeatQuick(_ session: JSONValue) -> Int {
        let definitions = Dictionary(activities.compactMap { a in a["id"]?.string.map { ($0, a) } }, uniquingKeysWith: { first, _ in first })
        let instances = QuickDraft.ordered(session)
        let entries = instances.compactMap { instance -> (JSONValue, JSONValue?)? in
            instance["activity_definition_id"]?.string.flatMap { definitions[$0] }.map { ($0, QuickDraft.recorded(instance)) }
        }
        var draft = QuickDraft()
        draft.add(entries)
        quick = draft
        return instances.count - entries.count
    }
}

/// A quick session being logged: its activities in order, each with what was entered.
public struct QuickDraft: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable {
        public let id: String
        public let activityId: String
        public let name: String
        public let hasSets: Bool
        /// `{metrics}` or `{sets: [{metrics, notes}]}`, plus `notes` (the plan editor's shape).
        public var value: JSONValue
        /// What was recorded last time, shown as placeholders.
        public let previous: JSONValue?
    }

    public static let maxActivities = 20
    public static let name = "Quick Session"

    public var startedAt: String?
    public var items: [Item] = []

    public init() {}

    /// addDraftActivities: up to the limit; the session starts when its first activity is added.
    public mutating func add(_ entries: [(definition: JSONValue, previous: JSONValue?)], at now: String = SessionOps.now(),
                             key: () -> String = { "quick-item-\(UUID().uuidString.lowercased())" }) {
        let room = Self.maxActivities - items.count
        let added = entries.filter { $0.definition["id"]?.string != nil }.prefix(max(0, room)).map { entry -> Item in
            let sets = entry.definition["has_sets"]?.bool == true
            let count = max(1, entry.previous?["sets"]?.array?.count ?? 0)
            return Item(id: key(), activityId: entry.definition["id"]?.string ?? "", name: entry.definition["name"]?.string ?? "Activity",
                        hasSets: sets,
                        value: sets ? ["sets": .array(Array(repeating: ["metrics": [], "notes": .null], count: count))] : .null,
                        previous: entry.previous)
        }
        guard !added.isEmpty else { return }
        items += added
        startedAt = startedAt ?? now
    }

    public mutating func move(_ index: Int, by direction: Int) {
        let target = index + direction
        guard items.indices.contains(index), items.indices.contains(target) else { return }
        items.swapAt(index, target)
    }

    static func hasValue(_ value: JSONValue?) -> Bool {
        guard let value, !value.isNull else { return false }
        return !(value.string?.trimmingCharacters(in: .whitespaces).isEmpty ?? false)
    }

    /// sanitizeMetrics: entered values, numeric where they can be, without blanks.
    public static func sanitize(_ metrics: [JSONValue]) -> [JSONValue] {
        metrics.compactMap { metric in
            guard hasValue(metric["value"]) else { return nil }
            let raw = metric["value"]!
            let value: JSONValue = raw.string.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }.map(JSONValue.number) ?? raw
            var row: [String: JSONValue] = ["metric_id": metric["metric_id"] ?? metric["metric_definition_id"] ?? .null, "value": value]
            if let split = metric["split_id"], !split.isNull { row["split_id"] = split }
            return .object(row)
        }
    }

    static func note(_ value: JSONValue?) -> JSONValue {
        guard let text = value?.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .null }
        return .string(text)
    }

    /// buildQuickSessionPayload.
    public var payload: JSONValue {
        var body: [String: JSONValue] = ["name": .string(Self.name)]
        if let startedAt { body["session_start"] = .string(startedAt) }
        body["activity_instances"] = .array(items.map { item in
            let sets: [JSONValue] = item.hasSets
                ? (item.value["sets"]?.array ?? []).map { set -> JSONValue in
                    ["completed": true, "metrics": .array(Self.sanitize(set["metrics"]?.array ?? [])), "notes": Self.note(set["notes"])]
                }.filter { !($0["metrics"]?.array ?? []).isEmpty || !($0["notes"]?.isNull ?? true) }
                : []
            return ["activity_definition_id": .string(item.activityId), "has_sets": .bool(item.hasSets),
                    "notes": .string(item.value["notes"]?.string ?? ""),
                    "metrics": .array(item.hasSets ? [] : Self.sanitize(item.value["metrics"]?.array ?? [])), "sets": .array(sets)]
        })
        return .object(body)
    }

    /// recordedValues: what an instance recorded, in the plan editor's shape; nil when nothing.
    public static func recorded(_ instance: JSONValue) -> JSONValue? {
        let metrics = sanitize((instance["metrics"] ?? instance["metric_values"])?.array ?? [])
        let sets: [JSONValue] = (instance["sets"]?.array ?? []).map { ["metrics": .array(sanitize($0["metrics"]?.array ?? [])), "notes": note($0["notes"])] }
        let notes = note(instance["notes"])
        guard !metrics.isEmpty || !notes.isNull || sets.contains(where: { !($0["metrics"]?.array ?? []).isEmpty || !($0["notes"]?.isNull ?? true) })
        else { return nil }
        var result: [String: JSONValue] = sets.isEmpty ? ["metrics": .array(metrics)] : ["sets": .array(sets)]
        if !notes.isNull { result["notes"] = notes }
        return .object(result)
    }

    /// orderedSessionInstances: in the session's order.
    public static func ordered(_ session: JSONValue) -> [JSONValue] {
        let instances = session["activity_instances"]?.array ?? []
        let ids = (session["attributes"]?["session_data"]?["activity_ids"]?.array ?? []).compactMap(\.string)
        guard !ids.isEmpty else { return instances }
        let byId = Dictionary(instances.compactMap { i in i["id"]?.string.map { ($0, i) } }, uniquingKeysWith: { first, _ in first })
        let listed = ids.compactMap { byId[$0] }
        let listedIds = Set(listed.compactMap { $0["id"]?.string })
        return listed + instances.filter { !listedIds.contains($0["id"]?.string ?? "") }
    }

    /// distinctQuickSessions: one per set of activities.
    public static func distinct(_ sessions: [JSONValue], limit: Int) -> [JSONValue] {
        var seen = Set<String>()
        var result: [JSONValue] = []
        for session in sessions {
            let key = Set(ordered(session).compactMap { $0["activity_definition_id"]?.string }).sorted().joined(separator: "|")
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            result.append(session)
            if result.count == limit { break }
        }
        return result
    }
}
