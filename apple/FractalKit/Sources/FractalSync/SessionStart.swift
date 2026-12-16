import FractalAPI
import FractalDomain
import Foundation

/// Starting and logging sessions on this device, as client/src/offline/sessionStart.js and
/// useQuickSessionCompletion.js queue them: the same kinds, requests and bodies. Every id the server
/// would choose is chosen here (or derived as the server derives it), so the session can be used
/// before it syncs.
public enum SessionStart {
    /// What a template's items plan, by item key.
    static func prescriptions(_ template: JSONValue) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for section in template["template_data"]?["sections"]?.array ?? [] {
            let items = section["items"]?.array ?? section["activities"]?.array ?? section["exercises"]?.array ?? []
            for item in items {
                if let key = item["item_key"]?.string, let plan = item["prescription"], !plan.isNull { result[key] = plan }
            }
        }
        return result
    }

    /// buildInstance: a placeholder, with the plan's tags and its planned sets when there is a plan.
    static func instance(id: String, sessionId: String, definition: JSONValue, prescription: JSONValue?, tags: [String: JSONValue],
                         groupName: String?, at: String) -> JSONValue {
        let base = SessionOps.placeholder(id: id, sessionId: sessionId, definition: definition, groupName: groupName, at: at)
        guard let prescription, var object = base.object else { return base }
        let planned = { (ids: JSONValue?) in (ids?.array ?? []).compactMap { $0.string.flatMap { tags[$0] } } }
        let inherited = planned(prescription["tags"])
        var sets: [JSONValue] = []
        if definition["has_sets"]?.bool == true {
            for (index, set) in (prescription["sets"]?.array ?? []).enumerated() {
                let own = planned(set["tags"])
                let row: [String: JSONValue] = [
                    "id": .string(CircuitIds.plannedSetId(instance: id, index: index)), "sort_order": .number(Double(index)),
                    "status": "planned", "completed": false, "duration_seconds": .null, "notes": .null, "metrics": [],
                    "tag_assignment_version": 1, "tags": .array(own), "inherited_tags": .array(inherited),
                    "effective_tags": .array(inherited + own),
                ]
                sets.append(.object(row))
            }
        }
        object["prescription"] = prescription
        object["tags"] = .array(inherited)
        object["sets"] = .array(sets)
        return .object(object)
    }

    /// buildOfflineSession and startSessionOffline: the `session.start` op for `payload` (a Create
    /// Session body), or nil when an activity or circuit it uses isn't on this device. Dated plans are
    /// resolved by the server, so a session started offline follows its template.
    public static func offline(rootId: String, template: JSONValue, payload: JSONValue, definitions: [String: JSONValue],
                               circuits: [String: JSONValue], tags: [String: JSONValue], groupNames: [String: String],
                               sessionId: String = RecordOps.newId(), newId: () -> String = RecordOps.newId,
                               at: String = SessionOps.now()) -> OpDraft? {
        let plans = prescriptions(template)
        var instances: [JSONValue] = []
        var creates = [sessionId]
        var bodySections: [JSONValue] = []
        var sections: [JSONValue] = []
        for section in payload["session_data"]?["sections"]?.array ?? [] {
            var bodyItems: [JSONValue] = []
            var items: [JSONValue] = []
            for source in section["items"]?.array ?? [] {
                let plan = source["item_key"]?.string.flatMap { plans[$0] }
                var item = source.object ?? [:]
                if source["type"]?.string == "circuit" {
                    guard let definition = source["circuit_definition_id"]?.string.flatMap({ circuits[$0] }) else { return nil }
                    let runId = newId()
                    item["circuit_run_id"] = .string(runId)
                    let built = CircuitOps.placeholderRun(rootId: rootId, sessionId: sessionId, definition: definition, runId: runId,
                                                          rounds: max(1, plan?["rounds"]?.array?.count ?? 0), prescription: plan, at: at)
                    instances += built.instances
                    creates += built.creates
                    items.append(["type": "circuit", "circuit_run_id": .string(runId), "circuit": built.run])
                } else {
                    guard let definition = source["activity_definition_id"]?.string.flatMap({ definitions[$0] }) else { return nil }
                    let instanceId = newId()
                    item["instance_id"] = .string(instanceId)
                    let built = instance(id: instanceId, sessionId: sessionId, definition: definition, prescription: plan, tags: tags,
                                         groupName: definition["group_id"]?.string.flatMap { groupNames[$0] }, at: at)
                    instances.append(built)
                    creates.append(instanceId)
                    items.append(["type": "activity", "activity_instance_id": .string(instanceId), "activity": built])
                }
                bodyItems.append(.object(item))
            }
            var bodySection = section.object ?? [:]
            bodySection["items"] = .array(bodyItems)
            bodySections.append(.object(bodySection))
            var shown = section.object ?? [:]
            shown["items"] = .array(items)
            sections.append(.object(shown))
        }
        var sessionData = payload["session_data"]?.object ?? [:]
        var body = payload.object ?? [:]
        body.removeValue(forKey: "plan_ref")
        body["id"] = .string(sessionId)
        sessionData["sections"] = .array(bodySections)
        body["session_data"] = .object(sessionData)
        sessionData["sections"] = .array(sections)
        let context = payload["session_data"]?["program_context"].nonNull
        var session: [String: JSONValue] = [
            "id": .string(sessionId), "root_id": .string(rootId), "name": payload["name"] ?? "", "description": payload["description"] ?? "",
            "session_start": payload["session_start"] ?? .null, "session_end": .null, "duration_minutes": payload["duration_minutes"] ?? .null,
            "total_duration_seconds": .null, "is_paused": false, "last_paused_at": .null, "total_paused_seconds": 0,
            "template_id": payload["template_id"] ?? .null, "program_day_id": context?["day_id"] ?? .null,
            "program_id": context?["program_id"] ?? .null, "program_block_id": context?["block_id"] ?? .null,
            "program_session_plan_id": .null, "completed": false, "completed_at": .null, "created_at": .string(at), "updated_at": .string(at),
            "attributes": ["id": .string(sessionId), "type": "Session", "session_start": payload["session_start"] ?? .null,
                           "completed": false, "session_data": .object(sessionData)],
            "stats": ["template": [:], "activity_durations": [:]], "activity_instances": .array(instances), "notes": [],
            "session_type": "normal", "template_color": payload["session_data"]?["template_color"] ?? .null,
            "session_goals": [], "completed_goals": [],
        ]
        if let context { session["program_info"] = context }
        return OpDraft(scope: sessionId, kind: "session.start", method: "POST", path: "\(rootId)/sessions", body: .object(body),
                       effects: [Effect(type: "session", id: sessionId, rootId: rootId, edits: [.replace(.object(session))])],
                       creates: creates)
    }

    /// useQuickSessionCompletion: a quick session, already complete, through the queue, so a dead zone
    /// never loses it. It shows in this phone's sessions at once.
    public static func quickComplete(rootId: String, payload: JSONValue, names: [String: String], id: String = RecordOps.newId(),
                                     at: String = SessionOps.now()) -> OpDraft {
        var body = payload.object ?? [:]
        body["id"] = .string(id)
        let start = payload["session_start"] ?? .string(at)
        let instances: [JSONValue] = (payload["activity_instances"]?.array ?? []).enumerated().map { index, row in
            let definitionId = row["activity_definition_id"]?.string ?? ""
            return ["id": .string("\(id):\(index)"), "session_id": .string(id), "activity_definition_id": .string(definitionId),
                    "name": .string(names[definitionId] ?? "Activity"), "definition_name": .string(names[definitionId] ?? "Activity"),
                    "completed": true, "has_sets": row["has_sets"] ?? false, "metrics": row["metrics"] ?? [], "sets": row["sets"] ?? [],
                    "notes": row["notes"] ?? .null, "time_start": .null, "time_stop": .null, "duration_seconds": .null, "tags": []]
        }
        let session: JSONValue = [
            "id": .string(id), "root_id": .string(rootId), "name": payload["name"] ?? "Quick Session", "session_type": "quick",
            "session_start": start, "session_end": .string(at), "completed": true, "completed_at": .string(at),
            "created_at": .string(at), "updated_at": .string(at), "activity_instances": .array(instances), "notes": [],
            "attributes": ["id": .string(id), "type": "Session", "session_start": start, "completed": true,
                           "session_data": ["session_type": "quick", "activity_ids": .array(instances.compactMap { $0["id"] })]],
        ]
        return OpDraft(scope: id, kind: "session.quick.complete", method: "POST", path: "\(rootId)/sessions/quick-complete",
                       body: .object(body), effects: [Effect(type: "session", id: id, rootId: rootId, edits: [.replace(session)])],
                       creates: [id])
    }
}
