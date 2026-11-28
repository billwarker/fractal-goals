import FractalAPI
import Foundation

/// In-session writes, as client/src/hooks/useOfflineSessionWrites.js and client/src/offline/sessionOps.js
/// queue them: the same kinds, requests, bodies, scopes and coalescing keys. Each op's effects patch the
/// mirrored session record the way the web's optimistic patches do, computed when the change is made.
///
/// The feed's session record repeats each instance three times (`activity_instances`, each section's
/// `exercises` and its `items[].activity`); edits reach all three. Circuit runs live in `items[].circuit`.
public enum SessionOps {
    public static func now() -> String { RecordOps.now() }

    public static let sessionData: [PathStep] = [.key("attributes"), .key("session_data")]

    /// Every copy of one instance in the session record.
    static func instancePaths(_ instanceId: String) -> [[PathStep]] {
        [[.key("activity_instances"), .id(instanceId)],
         sessionData + [.key("sections"), .all, .key("exercises"), .id(instanceId)],
         sessionData + [.key("sections"), .all, .key("items"), .match("activity_instance_id", instanceId), .key("activity")]]
    }

    static func instanceEdits(_ instanceId: String, _ fields: [String: JSONValue]) -> [Edit] {
        instancePaths(instanceId).flatMap { path in
            fields.sorted { $0.key < $1.key }.map { Edit.set(path + [.key($0.key)], $0.value) }
        }
    }

    /// A session field, at the top level and in `attributes` (the record carries both).
    static func sessionEdits(_ fields: [String: JSONValue]) -> [Edit] {
        fields.sorted { $0.key < $1.key }.flatMap { [Edit.set([.key($0.key)], $0.value), .set([.key("attributes"), .key($0.key)], $0.value)] }
    }

    public static func effect(_ session: JSONValue, _ edits: [Edit]) -> Effect {
        Effect(type: "session", id: session["id"]?.string ?? "", rootId: session["root_id"]?.string, edits: edits)
    }

    public static func instances(_ session: JSONValue) -> [JSONValue] { session["activity_instances"]?.array ?? [] }

    public static func instance(_ session: JSONValue, _ id: String) -> JSONValue? {
        instances(session).first { $0["id"]?.string == id }
    }

    public static func seconds(_ start: String?, _ end: String?) -> Double {
        guard let start = start.flatMap(ISO8601.parse), let end = end.flatMap(ISO8601.parse) else { return 0 }
        return max(0, (end.timeIntervalSince(start)).rounded(.down))
    }

    public static func isRunning(_ instance: JSONValue) -> Bool {
        instance["time_start"]?.string != nil && instance["time_stop"]?.string == nil && instance["completed"]?.bool != true
    }

    // MARK: Sessions

    /// PUT /sessions/{id}: the plan (`session_data`), completion, name and times. A draft save of the
    /// plan alone coalesces with the next one.
    public static func update(rootId: String, session: JSONValue, updates: [String: JSONValue], at: String = now()) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        var body = updates
        if updates["completed"]?.bool == true { body["occurred_at"] = .string(at) }
        var edits: [Edit] = []
        for (key, value) in updates.sorted(by: { $0.key < $1.key }) where key != "completed" && key != "session_data" {
            edits += sessionEdits([key: value])
        }
        if let data = updates["session_data"] { edits.append(.set(sessionData, data)) }
        if let completed = updates["completed"]?.bool {
            edits += sessionEdits(completion(session, completed: completed, at: at))
        }
        let draftSave = updates.count == 1 && updates["session_data"] != nil
        return OpDraft(scope: sessionId, kind: "session.update", method: "PUT", path: "\(rootId)/sessions/\(sessionId)",
                       body: .object(body), effects: [effect(session, edits)], entityIds: [sessionId],
                       coalesceKey: draftSave ? "session:\(sessionId):data" : nil)
    }

    /// applySessionCompletion: a paused session ends at its pause, else at its recorded end or now; quick
    /// sessions carry no end or duration.
    static func completion(_ session: JSONValue, completed: Bool, at: String) -> [String: JSONValue] {
        let field = { (key: String) in session[key].flatMap { $0.isNull ? nil : $0 } ?? session["attributes"]?[key] ?? .null }
        var fields: [String: JSONValue] = ["completed": .bool(completed), "completed_at": completed ? .string(at) : .null]
        if !completed {
            fields.merge(["session_end": .null, "total_duration_seconds": .null, "is_paused": false, "last_paused_at": .null]) { $1 }
        } else if !isQuick(session) {
            let start = field("session_start").string
            let pausedAt = field("last_paused_at").string
            var end = field("session_end").string ?? at
            if field("is_paused").bool == true, let pausedAt {
                end = start.flatMap { s in ISO8601.parse(s).flatMap { d in ISO8601.parse(pausedAt).map { d > $0 } } } == true ? start! : pausedAt
            }
            let paused = field("total_paused_seconds").number ?? 0
            fields.merge(["session_end": .string(end),
                          "total_duration_seconds": start.map { .number(max(0, seconds($0, end) - paused)) } ?? .null,
                          "is_paused": false, "last_paused_at": .null]) { $1 }
        }
        return fields
    }

    public static func isQuick(_ session: JSONValue) -> Bool {
        let data = session["attributes"]?["session_data"]
        return session["session_type"]?.string == "quick" || data?["session_type"]?.string == "quick"
    }

    /// POST /timers/session/{id}/pause: the session and its running instances pause.
    public static func pause(rootId: String, session: JSONValue, at: String = now()) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        var edits = sessionEdits(["is_paused": true, "last_paused_at": .string(at)])
        for instance in instances(session) where isRunning(instance) && instance["is_paused"]?.bool != true {
            edits += instanceEdits(instance["id"]?.string ?? "", ["is_paused": true, "last_paused_at": .string(at)])
        }
        return OpDraft(scope: sessionId, kind: "session.pause", method: "POST", path: "\(rootId)/timers/session/\(sessionId)/pause",
                       body: ["occurred_at": .string(at)], effects: [effect(session, edits)], entityIds: [sessionId])
    }

    /// POST /timers/session/{id}/resume: the pause is added to the session's and each paused instance's.
    public static func resume(rootId: String, session: JSONValue, at: String = now()) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let pausedFor = seconds(session["last_paused_at"]?.string, at)
        var edits = sessionEdits(["is_paused": false, "last_paused_at": .null,
                                  "total_paused_seconds": .number((session["total_paused_seconds"]?.number ?? 0) + pausedFor)])
        for instance in instances(session) where instance["is_paused"]?.bool == true {
            let paused = seconds(instance["last_paused_at"]?.string, at)
            edits += instanceEdits(instance["id"]?.string ?? "", [
                "is_paused": false, "last_paused_at": .null,
                "total_paused_seconds": .number((instance["total_paused_seconds"]?.number ?? 0) + paused)])
        }
        return OpDraft(scope: sessionId, kind: "session.resume", method: "POST", path: "\(rootId)/timers/session/\(sessionId)/resume",
                       body: ["occurred_at": .string(at)], effects: [effect(session, edits)], entityIds: [sessionId])
    }

    // MARK: Timers

    public enum TimerAction: String, Sendable { case start, complete, reset }

    /// Why a timer can't start: another item is running (the server's `active_work_exists`).
    public struct TimerConflict: Error, Sendable {
        public let running: JSONValue
        public let message: String
    }

    /// The activity-instance timer: start (optionally switching from the running one), complete, reset.
    public static func timer(rootId: String, session: JSONValue, instanceId: String, action: TimerAction,
                             targetSeconds: Double? = nil, switching: Bool = false, at: String = now()) throws -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        guard let instance = instance(session, instanceId) else { throw TimerConflict(running: .null, message: "Activity not found") }
        let running = instances(session).first { $0["id"]?.string != instanceId && isRunning($0) }
        if action == .start, circuitRuns(session).contains(where: { ["active", "paused"].contains($0["status"]?.string ?? "") }) {
            throw TimerConflict(running: .null, message: "Pause or complete the active circuit before starting an activity")
        }
        if action == .start, let running, !switching {
            throw TimerConflict(running: running, message: "Another session item is already accruing work time")
        }
        let method = "POST", path: String, body: JSONValue
        var edits: [Edit]
        switch action {
        case .start:
            var fields: [String: JSONValue] = ["session_id": .string(sessionId),
                                               "activity_definition_id": instance["activity_definition_id"] ?? .null,
                                               "occurred_at": .string(at)]
            if let targetSeconds { fields["target_duration_seconds"] = .number(targetSeconds) }
            if switching { fields["switch"] = true }
            path = "\(rootId)/activity-instances/\(instanceId)/start"
            body = .object(fields)
            let paused = session["is_paused"]?.bool == true
            var started: [String: JSONValue] = ["time_start": .string(at), "time_stop": .null, "duration_seconds": .null,
                                                "completed": false, "is_paused": .bool(paused),
                                                "last_paused_at": paused ? .string(at) : .null]
            if let targetSeconds { started["target_duration_seconds"] = .number(targetSeconds) }
            edits = instanceEdits(instanceId, started)
            if switching, let running, let runningId = running["id"]?.string {
                edits += instanceEdits(runningId, completed(running, at: at))
            }
        case .complete:
            path = "\(rootId)/activity-instances/\(instanceId)/complete"
            body = ["occurred_at": .string(at)]
            edits = instanceEdits(instanceId, completed(instance, at: at))
        case .reset:
            let cleared: [String: JSONValue] = ["time_start": .null, "time_stop": .null, "duration_seconds": .null,
                                                "target_duration_seconds": .null, "completed": false]
            let update = instanceUpdateRequest(rootId: rootId, sessionId: sessionId, instance: instance, updates: cleared)
            edits = instanceEdits(instanceId, cleared.merging(["is_paused": false, "last_paused_at": .null]) { $1 })
            return OpDraft(scope: sessionId, kind: "session.timer", method: update.method, path: update.path, body: update.body,
                           effects: [effect(session, edits)], entityIds: [instanceId])
        }
        return OpDraft(scope: sessionId, kind: "session.timer", method: method, path: path, body: body,
                       effects: [effect(session, edits)],
                       entityIds: [instanceId] + (switching ? [running?["id"]?.string].compactMap { $0 } : []))
    }

    /// completeInstance: never started ends at once with no time; else its duration excludes pauses.
    static func completed(_ instance: JSONValue, at: String) -> [String: JSONValue] {
        guard let start = instance["time_start"]?.string else {
            return ["time_start": .string(at), "time_stop": .string(at), "duration_seconds": 0, "completed": true,
                    "is_paused": false, "last_paused_at": .null]
        }
        let pausedSoFar = instance["is_paused"]?.bool == true ? seconds(instance["last_paused_at"]?.string, at) : 0
        let totalPaused = (instance["total_paused_seconds"]?.number ?? 0) + pausedSoFar
        return ["time_stop": .string(at), "is_paused": false, "last_paused_at": .null,
                "total_paused_seconds": .number(totalPaused),
                "duration_seconds": .number(max(0, seconds(start, at) - totalPaused)), "completed": true]
    }

    // MARK: Instances

    /// normalizeMetricValue: blank is nothing; a number typed as text is a number.
    static func metricValue(_ raw: JSONValue?) -> JSONValue? {
        guard let raw, !raw.isNull else { return nil }
        guard let text = raw.string else { return raw }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        return Double(trimmed).map(JSONValue.number) ?? raw
    }

    /// buildInstanceUpdateRequest: single metrics go to …/metrics; everything else to the instance.
    static func instanceUpdateRequest(rootId: String, sessionId: String, instance: JSONValue,
                                      updates: [String: JSONValue]) -> (method: String, path: String, body: JSONValue) {
        let instanceId = instance["id"]?.string ?? ""
        if let metrics = updates["metrics"] {
            let rows: [JSONValue] = (metrics.array ?? []).compactMap { metric in
                guard let id = (metric["metric_id"] ?? metric["metric_definition_id"])?.string,
                      let value = metricValue(metric["value"]) else { return nil }
                return ["value": value, "metric_id": .string(id),
                        "split_id": (metric["split_id"]?.string ?? metric["split_definition_id"]?.string).map(JSONValue.string) ?? .null]
            }
            return ("PUT", "\(rootId)/sessions/\(sessionId)/activities/\(instanceId)/metrics", ["metrics": .array(rows)])
        }
        var body = updates
        body["session_id"] = .string(sessionId)
        body["activity_definition_id"] = instance["activity_definition_id"] ?? .null
        if let sets = updates["sets"] {
            body["sets"] = .array((sets.array ?? []).map { set in
                var row = set.object ?? [:]
                row["metrics"] = .array((set["metrics"]?.array ?? []).filter { metric in
                    guard let value = metric["value"], !value.isNull else { return false }
                    return value.string.map { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? true
                })
                return .object(row)
            })
        }
        return ("PUT", "\(rootId)/activity-instances/\(instanceId)", .object(body))
    }

    /// What the edited list held before (`base_sets`/`base_metrics`), so the server keeps another device's
    /// additions to it. A save replacing an unsent one began from what that one began from.
    static func instanceBase(_ instance: JSONValue, updates: [String: JSONValue], replaced: JSONValue?) -> [String: JSONValue] {
        let metric = { (row: JSONValue) -> JSONValue in
            ["metric_id": row["metric_id"] ?? row["metric_definition_id"] ?? .null,
             "split_id": row["split_id"].flatMap { $0.isNull ? nil : $0 } ?? .null, "value": row["value"] ?? .null]
        }
        if updates["metrics"] != nil {
            if let before = replaced?["base_metrics"] { return ["base_metrics": before] }
            let entered = (instance["metrics"]?.array ?? []).filter { metricValue($0["value"]) != nil }
            return ["base_metrics": .array(entered.map { row in
                var value = metric(row).object ?? [:]
                value["value"] = metricValue(row["value"]) ?? .null
                return .object(value)
            })]
        }
        guard updates["sets"] != nil else { return [:] }
        if let before = replaced?["base_sets"] { return ["base_sets": before] }
        return ["base_sets": .array((instance["sets"]?.array ?? []).map { set in
            ["id": set["id"] ?? set["instance_id"] ?? .null, "status": set["status"] ?? .null,
             "completed": set["completed"] ?? .null, "duration_seconds": set["duration_seconds"] ?? .null,
             "notes": set["notes"] ?? .null, "metrics": .array((set["metrics"]?.array ?? []).map(metric))]
        })]
    }

    public static func instanceCoalesceKey(_ instanceId: String, _ updates: [String: JSONValue]) -> String {
        "instance:\(instanceId):\(updates.keys.sorted().joined(separator: ","))"
    }

    /// Edits an instance's sets, metrics, times or notes. `replaced` is the unsent op this one coalesces with.
    public static func updateInstance(rootId: String, session: JSONValue, instanceId: String, updates requested: [String: JSONValue],
                                      replaced: JSONValue? = nil) -> OpDraft? {
        let sessionId = session["id"]?.string ?? ""
        guard let instance = instance(session, instanceId) else { return nil }
        var updates = requested
        // Sets keep one id from the moment they are added.
        if let sets = updates["sets"]?.array {
            updates["sets"] = .array(sets.map { set in
                var row = set.object ?? [:]
                if row["id"]?.string == nil { row["id"] = row["instance_id"].flatMap { $0.isNull ? nil : $0 } ?? .string(RecordOps.newId()) }
                return .object(row)
            })
        }
        let request = instanceUpdateRequest(rootId: rootId, sessionId: sessionId, instance: instance, updates: updates)
        var body = request.body.object ?? [:]
        body.merge(instanceBase(instance, updates: updates, replaced: replaced)) { $1 }
        return OpDraft(scope: sessionId, kind: "session.instance.update", method: request.method, path: request.path,
                       body: .object(body), effects: [effect(session, instanceEdits(instanceId, updates))],
                       entityIds: [instanceId], coalesceKey: instanceCoalesceKey(instanceId, updates))
    }

    /// buildPlaceholderInstance: an instance made on this device, shaped like serialize_activity_instance.
    public static func placeholder(id: String, sessionId: String, definition: JSONValue, groupName: String?, at: String) -> JSONValue {
        ["id": .string(id), "session_id": .string(sessionId), "activity_definition_id": definition["id"] ?? .null,
         "associated_goal_ids": [], "name": definition["name"] ?? "", "definition_name": definition["name"] ?? "",
         "group_name": groupName.map(JSONValue.string) ?? .null, "created_at": .string(at),
         "time_start": .null, "time_stop": .null, "duration_seconds": .null, "target_duration_seconds": .null,
         "is_paused": false, "last_paused_at": .null, "total_paused_seconds": 0, "completed": false, "notes": .null,
         "has_sets": .bool(definition["has_sets"]?.bool == true), "has_metrics": .bool(definition["has_metrics"]?.bool == true),
         "sets": [], "data": [:], "metric_values": [], "metrics": [], "tags": [], "tag_assignment_version": 0,
         "comparison_context": ["mode": "same_tags", "tag_ids": [], "tags": [], "same_template": false, "same_program_day": false,
                                "template": .null, "program_day": .null, "remembered_for": .null, "version": 1],
         "progress_comparison": .null, "prescription": .null]
    }

    /// Adds an activity to a section (after another instance, when duplicating).
    public static func addActivity(rootId: String, session: JSONValue, sectionIndex: Int, definition: JSONValue,
                                   groupName: String? = nil, after: String? = nil, id: String = RecordOps.newId(),
                                   at: String = now()) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let instance = placeholder(id: id, sessionId: sessionId, definition: definition, groupName: groupName, at: at)
        let section = sessionData + [.key("sections"), .index(sectionIndex)]
        let sections = session["attributes"]?["session_data"]?["sections"]?.array ?? []
        let items = sections.indices.contains(sectionIndex) ? sections[sectionIndex]["items"]?.array ?? [] : []
        let afterIndex = after.flatMap { a in items.firstIndex { $0["activity_instance_id"]?.string == a } }
        var exercise = instance.object ?? [:]
        exercise.merge(["type": "activity", "instance_id": .string(id), "activity_id": definition["id"] ?? .null]) { $1 }
        let edits: [Edit] = [
            .upsert([.key("activity_instances")], instance),
            .upsertBy(section + [.key("items")], key: "activity_instance_id",
                      value: ["type": "activity", "activity_instance_id": .string(id), "activity": .object(exercise)],
                      index: afterIndex.map { $0 + 1 }),
            .upsert(section + [.key("exercises")], .object(exercise)),
        ]
        return OpDraft(scope: sessionId, kind: "session.activity.add", method: "POST", path: "\(rootId)/sessions/\(sessionId)/activities",
                       body: ["activity_definition_id": definition["id"] ?? .null, "section_index": .number(Double(sectionIndex)),
                              "instance_id": .string(id)],
                       effects: [effect(session, edits)], creates: [id])
    }

    /// Removes an instance (its notes go with it on the server).
    public static func removeActivity(rootId: String, session: JSONValue, instanceId: String) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let sections = sessionData + [.key("sections"), .all]
        let edits: [Edit] = [
            .remove([.key("activity_instances"), .id(instanceId)]),
            .remove(sections + [.key("exercises"), .id(instanceId)]),
            .remove(sections + [.key("items"), .match("activity_instance_id", instanceId)]),
        ]
        return OpDraft(scope: sessionId, kind: "session.activity.remove", method: "DELETE",
                       path: "\(rootId)/sessions/\(sessionId)/activities/\(instanceId)",
                       effects: [effect(session, edits)], entityIds: [instanceId], supersedes: [instanceId])
    }

    /// Links or unlinks a goal; a link and an unlink made offline cancel out before sending.
    public static func goalLink(rootId: String, session: JSONValue, instanceId: String, goalId: String, remove: Bool) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let linkKey = "goal-link:\(instanceId):\(goalId)", unlinkKey = "goal-unlink:\(instanceId):\(goalId)"
        var ids = Set(instance(session, instanceId)?["associated_goal_ids"]?.array?.compactMap(\.string) ?? [])
        if remove { ids.remove(goalId) } else { ids.insert(goalId) }
        return OpDraft(scope: sessionId, kind: "session.instance.goal-link", method: remove ? "DELETE" : "POST",
                       path: remove ? "\(rootId)/activity-instances/\(instanceId)/goals/\(goalId)" : "\(rootId)/activity-instances/\(instanceId)/goals",
                       body: remove ? nil : ["goal_id": .string(goalId)],
                       effects: [effect(session, instanceEdits(instanceId, ["associated_goal_ids": .array(ids.sorted().map(JSONValue.string))]))],
                       entityIds: [instanceId], creates: [remove ? unlinkKey : linkKey], supersedes: [remove ? linkKey : unlinkKey])
    }

    /// Replaces an instance's tags, or one set's (last write wins, so no version).
    public static func tags(rootId: String, session: JSONValue, instanceId: String, setId: String? = nil,
                            tags: [JSONValue]) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let tagIds = tags.compactMap { $0["id"] }
        let edits: [Edit] = if let setId {
            instancePaths(instanceId).map { .set($0 + [.key("sets"), .id(setId), .key("tags")], .array(tags)) }
        } else {
            instanceEdits(instanceId, ["tags": .array(tags)])
        }
        return OpDraft(scope: sessionId, kind: setId == nil ? "session.instance.tags" : "session.set.tags", method: "PUT",
                       path: setId.map { "\(rootId)/activity-sets/\($0)/tags" } ?? "\(rootId)/activity-instances/\(instanceId)/tags",
                       body: ["tag_ids": .array(tagIds)], effects: [effect(session, edits)],
                       entityIds: [instanceId] + (setId.map { [$0] } ?? []), coalesceKey: "tags:\(setId ?? instanceId)")
    }

    /// What an instance's progress compares against: 'same_tags', 'tags' (these ones) or 'all', within
    /// the same template or program day.
    public static func progressComparison(rootId: String, session: JSONValue, instanceId: String, mode: String, tags: [JSONValue] = [],
                                          sameTemplate: Bool, sameProgramDay: Bool) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let tagIds = mode == "tags" ? tags.compactMap { $0["id"] } : []
        let base = instance(session, instanceId)?["comparison_context"]?.object ?? [:]
        let context = base.merging(["mode": .string(mode), "tag_ids": .array(tagIds), "tags": .array(mode == "tags" ? tags : []),
                                    "same_template": .bool(sameTemplate), "same_program_day": .bool(sameProgramDay)]) { $1 }
        return OpDraft(scope: sessionId, kind: "session.instance.progress-comparison", method: "PUT",
                       path: "\(rootId)/activity-instances/\(instanceId)/progress-comparison",
                       body: ["mode": .string(mode), "tag_ids": .array(tagIds), "same_template": .bool(sameTemplate),
                              "same_program_day": .bool(sameProgramDay)],
                       effects: [effect(session, instanceEdits(instanceId, ["comparison_context": .object(context)]))],
                       entityIds: [instanceId], coalesceKey: "progress-comparison:\(instanceId)")
    }

    // MARK: Notes

    /// A note written in the session: queued with the session's changes, so it follows the instance it's on.
    public static func noteCreate(rootId: String, sessionId: String, fields: [String: JSONValue], id: String = RecordOps.newId(),
                                  at: String = now()) -> OpDraft {
        var draft = RecordOps.noteCreate(rootId: rootId, id: id, fields: fields, at: at)
        draft.scope = sessionId
        draft.kind = "session.note.create"
        draft.entityIds = fields["activity_instance_id"]?.string.map { [$0] } ?? []
        return draft
    }

    public static func noteUpdate(rootId: String, sessionId: String, noteId: String, fields: [String: JSONValue]) -> OpDraft {
        let key = fields.keys.sorted().first ?? "content"
        return OpDraft(scope: sessionId, kind: "session.note.update", method: "PUT", path: "\(rootId)/notes/\(noteId)",
                       body: .object(fields),
                       effects: [Effect(type: "note", id: noteId, rootId: rootId,
                                        edits: fields.sorted { $0.key < $1.key }.map { .set([.key($0.key)], $0.value) })],
                       entityIds: [noteId], coalesceKey: "note:\(noteId):\(key)")
    }

    /// Pin to (or unpin from) the next session or the next instance of the note's activity: the
    /// request sends a flag; the note shows "pending" until the server delivers it.
    public static func carryForward(rootId: String, sessionId: String, noteId: String, on: Bool) -> OpDraft {
        OpDraft(scope: sessionId, kind: "session.note.update", method: "PUT", path: "\(rootId)/notes/\(noteId)",
                body: ["carry_forward": .bool(on)],
                effects: [Effect(type: "note", id: noteId, rootId: rootId,
                                 edits: [.set([.key("carry_forward")], on ? "pending" : .null)])],
                entityIds: [noteId], coalesceKey: "note:\(noteId):carry_forward")
    }

    public static func noteDelete(rootId: String, sessionId: String, noteId: String) -> OpDraft {
        OpDraft(scope: sessionId, kind: "session.note.delete", method: "DELETE", path: "\(rootId)/notes/\(noteId)",
                effects: [Effect(type: "note", id: noteId, rootId: rootId, edits: [.delete])],
                entityIds: [noteId], supersedes: [noteId])
    }

    // MARK: Circuits

    /// The session's circuit runs, from its sections' items.
    public static func circuitRuns(_ session: JSONValue) -> [JSONValue] {
        (session["attributes"]?["session_data"]?["sections"]?.array ?? []).flatMap { section in
            (section["items"]?.array ?? []).compactMap { $0["type"]?.string == "circuit" ? $0["circuit"] : nil }
        }
    }
}
