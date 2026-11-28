import FractalAPI
import FractalDomain
import Foundation

/// The Programs page's edits (ProgramCalendarPage, useProgramLogic, ProgramDayPane): programs, blocks,
/// program days, events, a date's schedule, session credit and notes. All are direct requests on the
/// web too, so they need a connection; each reloads the calendar after.
extension ProgramCalendarModel {
    public struct ProgramValues: Sendable, Equatable {
        public var name = ""
        public var description = ""
        public var color: String?
        public var startDate = ""
        public var endDate = ""
        public var goalIds: [String] = []
        public init() {}

        public init(program: JSONValue) {
            name = program["name"]?.string ?? ""
            description = program["description"]?.string ?? ""
            color = program["color"]?.string
            startDate = String((program["start_date"]?.string ?? "").prefix(10))
            endDate = String((program["end_date"]?.string ?? "").prefix(10))
            goalIds = program["goal_ids"]?.array?.compactMap(\.string) ?? []
        }

        /// ProgramBuilder's validateForm.
        public var errors: [String: String] {
            var errors: [String: String] = [:]
            if name.trimmingCharacters(in: .whitespaces).isEmpty { errors["name"] = "Program name is required" }
            if goalIds.isEmpty { errors["goals"] = "At least one goal must be selected" }
            if startDate.isEmpty { errors["startDate"] = "Start date is required" }
            if endDate.isEmpty { errors["endDate"] = "End date is required" }
            if !startDate.isEmpty, !endDate.isEmpty, startDate >= endDate { errors["dateRange"] = "End date must be after start date" }
            return errors
        }

        var payload: JSONValue {
            ["name": .string(name), "description": .string(description), "color": color.map(JSONValue.string) ?? .null,
             "start_date": .string(startDate), "end_date": .string(endDate), "selectedGoals": .array(goalIds.map(JSONValue.string))]
        }
    }

    func send(_ method: String, _ path: String, body: JSONValue? = nil, query: [String: String] = [:]) async throws -> JSONValue? {
        let answer = try await OnlineAction.send(app, method, path, body: body, query: query)
        await load()
        return answer
    }

    /// The synced program by id (with its blocks and days).
    public func syncedProgram(_ id: String?) -> JSONValue? { syncedPrograms.first { $0["id"]?.string == id } }

    /// Create, edit, or duplicate (create, then copy the source's blocks and days shifted to the new start).
    @discardableResult
    public func saveProgram(_ values: ProgramValues, editing programId: String? = nil, duplicating source: JSONValue? = nil) async throws -> String? {
        if let programId {
            _ = try await send("PUT", "\(rootId)/programs/\(programId)", body: values.payload)
            return programId
        }
        let created = try await send("POST", "\(rootId)/programs", body: values.payload)
        guard let newId = created?["id"]?.string else { return nil }
        if let source { try await duplicateStructure(source, into: newId, startDate: values.startDate, goalIds: values.goalIds) }
        month = Self.monthStart(of: values.startDate)
        await load()
        return newId
    }

    /// duplicateProgramStructure.
    func duplicateStructure(_ source: JSONValue, into programId: String, startDate: String, goalIds: [String]) async throws {
        let offset = days(from: String((source["start_date"]?.string ?? "").prefix(10)), to: startDate)
        let shift = { (value: JSONValue?) -> JSONValue in
            value?.string.flatMap { self.shifted(String($0.prefix(10)), by: offset) }.map(JSONValue.string) ?? .null
        }
        for block in source["blocks"]?.array ?? [] {
            _ = try await OnlineAction.send(app, "POST", "\(rootId)/programs/\(programId)/blocks", body: [
                "name": block["name"] ?? "", "start_date": shift(block["start_date"]), "end_date": shift(block["end_date"]),
                "color": block["color"] ?? .null, "track_weeks": .bool(block["track_weeks"]?.bool == true),
                "week_start_day": block["week_start_day"] ?? .null,
            ])
        }
        for day in source["days"]?.array ?? [] {
            let configs: [JSONValue] = (day["templates"]?.array ?? []).enumerated().compactMap { index, template in
                guard let id = template["id"] else { return nil }
                return ["template_id": id, "is_required": .bool(template["is_required"]?.bool != false),
                        "order": template["order"] ?? .number(Double(index))]
            }
            let conditions: [JSONValue] = (day["activity_conditions"]?.array ?? []).filter { $0["activity_deleted"]?.bool != true }.map {
                ["activity_definition_id": $0["activity_definition_id"] ?? .null, "is_required": .bool($0["is_required"]?.bool != false),
                 "tag_ids": $0["tag_ids"] ?? [], "tag_match": $0["tag_match"] ?? "contains"]
            }
            let minimum = min(Int(day["completion_min_templates"]?.number ?? 0), configs.count + conditions.count)
            _ = try await OnlineAction.send(app, "POST", "\(rootId)/programs/\(programId)/days", body: [
                "name": day["name"] ?? "", "day_of_week": day["day_of_week"] ?? [],
                "repeat_every_weeks": day["repeat_every_weeks"] ?? 1,
                "scheduled_dates": .array((day["scheduled_dates"]?.array ?? []).map(shift).filter { !$0.isNull }),
                "excluded_dates": .array((day["excluded_dates"]?.array ?? []).map(shift).filter { !$0.isNull }),
                "template_ids": .array(configs.compactMap { $0["template_id"] }), "template_configs": .array(configs),
                "activity_conditions": .array(conditions),
                "completion_min_templates": minimum > 0 ? .number(Double(minimum)) : .null,
                "goal_ids": .array((day["goal_ids"]?.array ?? []).filter { goalIds.contains($0.string ?? "") }),
            ])
        }
    }

    func days(from start: String, to end: String) -> Int {
        guard let a = date(start), let b = date(end) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    func shifted(_ day: String, by offset: Int) -> String? {
        date(day).flatMap { calendar.date(byAdding: .day, value: offset, to: $0) }.map(string)
    }

    public func sessionCount(_ programId: String) async -> Int {
        Int((try? await OnlineAction.send(app, "GET", "\(rootId)/programs/\(programId)/session-count"))??["count"]?.number ?? 0)
    }

    public func deleteProgram(_ programId: String) async throws {
        _ = try await send("DELETE", "\(rootId)/programs/\(programId)")
    }

    // MARK: Blocks (ProgramBlockModal)

    public func saveBlock(programId: String, blockId: String?, name: String, start: String, end: String, color: String?, trackWeeks: Bool) async throws {
        let body: JSONValue = ["name": .string(name), "start_date": .string(start), "end_date": .string(end),
                               "color": color.map(JSONValue.string) ?? .null, "track_weeks": .bool(trackWeeks)]
        if let blockId {
            _ = try await send("PUT", "\(rootId)/programs/\(programId)/blocks/\(blockId)", body: body)
        } else {
            _ = try await send("POST", "\(rootId)/programs/\(programId)/blocks", body: body)
        }
    }

    public func deleteBlock(programId: String, blockId: String) async throws {
        _ = try await send("DELETE", "\(rootId)/programs/\(programId)/blocks/\(blockId)")
    }

    // MARK: Program days (ProgramDayModal)

    public struct DayValues: Sendable, Equatable {
        public var name = ""
        public var templateIds: [String] = []
        public var weekdays: [String] = []
        public var repeatEveryWeeks = 1
        public var dates: [String] = []
        public var minimum: Int?
        public var goalIds: [String] = []
        public var conditions: [Condition] = []
        public init() {}

        /// An activity the day asks for: done when it's completed in any session that day.
        public struct Condition: Sendable, Equatable, Identifiable {
            public var id = UUID()
            public var activityId: String
            public var required = true
            public var tagIds: [String] = []
            public var tagMatch = "contains"
            public init(activityId: String) { self.activityId = activityId }
        }

        /// How many items (templates and activities) the day has, for its completion minimum.
        public var itemCount: Int { templateIds.count + conditions.count }

        public init(day: JSONValue) {
            name = day["name"]?.string ?? ""
            templateIds = (day["templates"]?.array ?? []).compactMap { $0["id"]?.string }
            weekdays = day["day_of_week"]?.array?.compactMap(\.string) ?? []
            repeatEveryWeeks = Int(day["repeat_every_weeks"]?.number ?? 1)
            dates = day["scheduled_dates"]?.array?.compactMap(\.string) ?? []
            minimum = day["completion_min_templates"]?.number.map(Int.init)
            goalIds = day["goal_ids"]?.array?.compactMap(\.string) ?? []
            conditions = (day["activity_conditions"]?.array ?? []).filter { $0["activity_deleted"]?.bool != true }.compactMap { row in
                guard let id = row["activity_definition_id"]?.string else { return nil }
                var condition = Condition(activityId: id)
                condition.required = row["is_required"]?.bool != false
                condition.tagIds = row["tag_ids"]?.array?.compactMap(\.string) ?? []
                condition.tagMatch = row["tag_match"]?.string ?? "contains"
                return condition
            }
        }

        var payload: JSONValue {
            let configs: [JSONValue] = templateIds.enumerated().map { ["template_id": .string($1), "is_required": true, "order": .number(Double($0))] }
            return ["name": .string(name), "template_ids": .array(templateIds.map(JSONValue.string)), "template_configs": .array(configs),
                    "day_of_week": .array(weekdays.map(JSONValue.string)), "repeat_every_weeks": .number(Double(weekdays.isEmpty ? 1 : repeatEveryWeeks)),
                    "scheduled_dates": .array(dates.map(JSONValue.string)),
                    "activity_conditions": .array(conditions.map {
                        ["activity_definition_id": .string($0.activityId), "is_required": .bool($0.required),
                         "tag_ids": .array($0.tagIds.map(JSONValue.string)), "tag_match": .string($0.tagMatch)]
                    }),
                    "completion_min_templates": minimum.map { .number(Double(max(1, min($0, max(1, itemCount))))) } ?? .null,
                    "goal_ids": .array(goalIds.map(JSONValue.string))]
        }
    }

    public static let weekdayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    public func saveDay(programId: String, dayId: String?, values: DayValues) async throws {
        if let dayId {
            _ = try await send("PUT", "\(rootId)/programs/\(programId)/days/\(dayId)", body: values.payload)
        } else {
            _ = try await send("POST", "\(rootId)/programs/\(programId)/days", body: values.payload)
        }
    }

    public func deleteDay(programId: String, dayId: String) async throws {
        _ = try await send("DELETE", "\(rootId)/programs/\(programId)/days/\(dayId)")
    }

    // MARK: Events (CalendarPeriodModal)

    public static let periodKinds: [(value: String, label: String)] = [("vacation", "Vacation"), ("travel", "Travel"), ("illness", "Illness"), ("other", "Event")]

    public func savePeriod(id: String?, name: String, kind: String, start: String, end: String, protectsStreaks: Bool, notes: String) async throws {
        let body: JSONValue = ["name": .string(name.trimmingCharacters(in: .whitespaces)), "kind": .string(kind), "start_date": .string(start),
                               "end_date": .string(end), "protects_streaks": .bool(protectsStreaks), "notes": .string(notes)]
        if let id {
            _ = try await send("PUT", "\(rootId)/calendar-periods/\(id)", body: body)
        } else {
            _ = try await send("POST", "\(rootId)/calendar-periods", body: body)
        }
    }

    public func deletePeriod(_ id: String) async throws { _ = try await send("DELETE", "\(rootId)/calendar-periods/\(id)") }

    // MARK: A date (ProgramDayPane)

    /// GET …/day-read-model with the date's detail: its occurrences, sessions (with credit choices) and notes.
    public func makeDayDetail(programId: String, date: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/programs/\(programId)/day-read-model",
                   query: ["range_start": date, "range_end": date, "timezone": timeZone.identifier, "detail_date": date])
    }

    public func schedule(programId: String, dayId: String, on date: String) async throws {
        _ = try await send("POST", "\(rootId)/programs/\(programId)/days/\(dayId)/schedule", body: ["date": .string(date)])
    }

    public func unschedule(programId: String, dayId: String, on date: String) async throws {
        _ = try await send("POST", "\(rootId)/programs/\(programId)/days/\(dayId)/unschedule",
                           body: ["date": .string(date), "timezone": .string(timeZone.identifier)])
    }

    public func move(programId: String, dayId: String, from source: String, to target: String) async throws {
        _ = try await send("POST", "\(rootId)/programs/\(programId)/days/\(dayId)/move",
                           body: ["source_date": .string(source), "target_date": .string(target)])
    }

    /// sessionCreditActions: what the server lets this session count as on this date.
    nonisolated public static func creditActions(_ session: JSONValue, canEdit: Bool) -> [(label: String, disposition: String, templateId: String?)] {
        guard canEdit, session["completed"]?.bool == true else { return [] }
        let source = session["credit"]?["source"]?.string
        if source == "linked" || source == "template_match" { return [("Don’t count toward this day", "exclude", nil)] }
        var actions = (session["credit_options"]?.array ?? []).map { option in
            ("Count as \(option["name"]?.string ?? "")", "credit", option["template_id"]?.string)
        }
        if source == "manual" || session["excluded"]?.bool == true { actions.append(("Use automatic credit", "automatic", nil)) }
        return actions
    }

    public func setCredit(programId: String, date: String, sessionId: String, disposition: String, templateId: String?) async throws {
        var body: [String: JSONValue] = ["date": .string(date), "session_id": .string(sessionId), "disposition": .string(disposition),
                                         "timezone": .string(timeZone.identifier)]
        if let templateId { body["template_id"] = .string(templateId) }
        _ = try await send("PUT", "\(rootId)/programs/\(programId)/day-session-credits", body: .object(body))
    }

    public func addDateNote(programId: String, date: String, content: String) async throws {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        _ = try await send("POST", "\(rootId)/notes", body: ["content": .string(text), "attachments": [], "context_type": "program_date",
                                                              "context_id": .string(programId), "calendar_date": .string(date)])
    }

    public func deleteNote(_ noteId: String) async throws { _ = try await send("DELETE", "\(rootId)/notes/\(noteId)") }
}
