import FractalAPI
import FractalDomain
import Foundation

/// Circuit runs changed in a session, as client/src/hooks/useCircuitQueries.js queues them and
/// client/src/offline/circuitOps.js shows them: the same requests, and the run patched in the session
/// record (where the feed keeps it, in its section item) when the change is made.
public enum CircuitOps {
    static func runPath(_ runId: String) -> [PathStep] {
        SessionOps.sessionData + [.key("sections"), .all, .key("items"), .match("circuit_run_id", runId), .key("circuit")]
    }

    public static func run(_ session: JSONValue, _ runId: String) -> JSONValue? {
        SessionOps.circuitRuns(session).first { $0["id"]?.string == runId }
    }

    static func draft(_ session: JSONValue, kind: String, method: String, path: String, body: JSONValue? = nil, run: JSONValue?,
                      runId: String, extra: [Edit] = [], entityIds: [String], creates: [String] = [], supersedes: [String] = [],
                      coalesceKey: String? = nil) -> OpDraft {
        let edits = (run.map { [Edit.set(runPath(runId), $0)] } ?? []) + extra
        return OpDraft(scope: session["id"]?.string, kind: kind, method: method, path: path, body: body,
                       effects: [SessionOps.effect(session, edits)], entityIds: entityIds, creates: creates,
                       coalesceKey: coalesceKey, supersedes: supersedes)
    }

    public enum Action: String, Sendable { case start, complete, reset }

    /// Why a run can't start (assertCanStart).
    public struct Conflict: Error, Sendable { public let message: String }

    /// Start, complete or reset a run's timer (patchRun).
    public static func timer(rootId: String, session: JSONValue, runId: String, action: Action, at: String = SessionOps.now()) throws -> OpDraft? {
        guard var run = run(session, runId)?.object else { return nil }
        let base = "\(rootId)/circuit-runs/\(runId)"
        if action == .start {
            if session["is_paused"]?.bool == true { throw Conflict(message: "Resume the session before starting a circuit") }
            if SessionOps.circuitRuns(session).contains(where: { $0["id"]?.string != runId && ["active", "paused"].contains($0["status"]?.string ?? "") }) {
                throw Conflict(message: "Another circuit is already active in this session")
            }
            if let running = SessionOps.instances(session).first(where: SessionOps.isRunning) {
                throw Conflict(message: "\(running["name"]?.string ?? "Another activity") is still running")
            }
        }
        switch action {
        case .start:
            run.merge(["status": "active", "time_start": .string(at), "time_stop": .null, "duration_seconds": .null]) { $1 }
            return draft(session, kind: "session.circuit.run", method: "POST", path: "\(base)/start", body: ["occurred_at": .string(at)],
                         run: .object(run), runId: runId, entityIds: [runId])
        case .complete:
            let start = run["time_start"]?.string ?? at
            let paused = run["total_paused_seconds"]?.number ?? 0
            run.merge(["status": "completed", "time_start": .string(start), "time_stop": .string(at), "completed_at": .string(at),
                       "is_paused": false, "duration_seconds": .number(max(0, SessionOps.seconds(start, at) - paused))]) { $1 }
            return draft(session, kind: "session.circuit.run", method: "POST", path: "\(base)/complete", body: ["occurred_at": .string(at)],
                         run: .object(run), runId: runId, entityIds: [runId])
        case .reset:
            run.merge(["status": "planned", "time_start": .null, "time_stop": .null, "duration_seconds": .null, "completed_at": .null,
                       "total_paused_seconds": 0]) { $1 }
            return draft(session, kind: "session.circuit.run", method: "PATCH", path: "\(base)/timing",
                         body: ["time_start": .null, "time_stop": .null], run: .object(run), runId: runId, entityIds: [runId])
        }
    }

    /// Removes the run from the session (its item goes with it).
    public static func delete(rootId: String, session: JSONValue, runId: String) -> OpDraft {
        draft(session, kind: "session.circuit.run", method: "DELETE", path: "\(rootId)/circuit-runs/\(runId)", run: nil, runId: runId,
              extra: [.remove(SessionOps.sessionData + [.key("sections"), .all, .key("items"), .match("circuit_run_id", runId)])],
              entityIds: [runId], supersedes: [runId])
    }

    /// buildPlaceholderRound: a new round's members, with the ids the server derives from the round's.
    static func round(slots: [JSONValue], roundId: String, number: Int, tags: JSONValue) -> JSONValue {
        let ordered = slots.sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        let members: [JSONValue] = ordered.map { slot in
            let slotId = slot["id"]?.string ?? ""
            let sets = slot["has_sets"]?.bool == true
            return ["id": .string(CircuitIds.roundMemberId(round: roundId, runSlot: slotId)), "circuit_run_slot_id": .string(slotId),
                    "activity_instance_id": sets ? slot["activity_instance_id"] ?? .null
                        : .string(CircuitIds.roundMemberInstanceId(round: roundId, runSlot: slotId)),
                    "activity_set_id": sets ? .string(CircuitIds.roundMemberSetId(round: roundId, runSlot: slotId)) : .null,
                    "sort_order": slot["sort_order"] ?? 0, "metrics": []]
        }
        return ["id": .string(roundId), "round_number": .number(Double(number)), "tags": tags, "members": .array(members)]
    }

    /// + Add Round: the next round, its members, and an instance for each member without sets.
    public static func addRound(rootId: String, session: JSONValue, runId: String, roundId: String = RecordOps.newId(),
                                at: String = SessionOps.now()) -> OpDraft? {
        guard var run = run(session, runId)?.object else { return nil }
        let rounds = run["rounds"]?.array ?? []
        let number = (rounds.compactMap { $0["round_number"]?.number }.max() ?? 0) + 1
        let slots = run["slots"]?.array ?? []
        let round = round(slots: slots, roundId: roundId, number: Int(number), tags: run["tags"] ?? [])
        run["rounds"] = .array(rounds + [round])
        run["round_count"] = .number(Double(rounds.count + 1))
        let sessionId = session["id"]?.string ?? ""
        let instances: [JSONValue] = (round["members"]?.array ?? []).compactMap { member in
            guard member["activity_set_id"]?.isNull != false, let id = member["activity_instance_id"]?.string else { return nil }
            let slot = slots.first { $0["id"] == member["circuit_run_slot_id"] }
            return SessionOps.placeholder(id: id, sessionId: sessionId,
                                          definition: ["id": slot?["activity_definition_id"] ?? .null, "name": slot?["activity_name"] ?? "Activity",
                                                       "has_sets": slot?["has_sets"] ?? false, "has_metrics": slot?["has_metrics"] ?? false],
                                          groupName: nil, at: at)
        }
        let creates = roundIds(round)
        return draft(session, kind: "session.circuit.round.add", method: "POST", path: "\(rootId)/circuit-runs/\(runId)/rounds",
                     body: ["round_id": .string(roundId)], run: .object(run), runId: runId,
                     extra: instances.map { .upsert([.key("activity_instances")], $0) }, entityIds: [runId], creates: creates)
    }

    /// roundIds: what a new round creates (the round, its members, their sets and instances).
    static func roundIds(_ round: JSONValue) -> [String] {
        [round["id"]?.string].compactMap { $0 } + (round["members"]?.array ?? []).flatMap { member in
            ["id", "activity_set_id", "activity_instance_id"].compactMap { member[$0]?.string }
        }
    }

    /// buildPlaceholderRun: the run the server creates from a circuit definition, with the ids it
    /// derives from this run's id, inserted into the section (insertCircuitItem), with the activity
    /// instances its set-based slots and non-set members use.
    /// buildPlaceholderRun with placeholderCircuitInstances: a run of `definition` made on this device, with
    /// `rounds` rounds, the instances its slots and members need, and every id it creates.
    public static func placeholderRun(rootId: String, sessionId: String, definition: JSONValue, runId: String, rounds count: Int = 1,
                                      prescription: JSONValue? = nil, at: String) -> (run: JSONValue, instances: [JSONValue], creates: [String]) {
        let sources = (definition["slots"]?.array ?? []).sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        let slots: [JSONValue] = sources.map { source in
            let activity = source["activity"] ?? [:]
            let sets = activity["has_sets"]?.bool == true
            let sourceId = source["id"]?.string ?? ""
            return ["id": .string(CircuitIds.runSlotId(run: runId, sourceSlot: sourceId)), "source_slot_id": .string(sourceId),
                    "activity_definition_id": source["activity_definition_id"] ?? .null,
                    "activity_instance_id": sets ? .string(CircuitIds.runSlotInstanceId(run: runId, sourceSlot: sourceId)) : .null,
                    "sort_order": source["sort_order"] ?? 0, "activity_name": activity["name"] ?? "Activity", "has_sets": .bool(sets),
                    "has_metrics": .bool(activity["has_metrics"]?.bool == true),
                    "activity_schema": ["id": activity["id"] ?? .null, "name": activity["name"] ?? "Activity", "has_sets": .bool(sets),
                                        "has_metrics": .bool(activity["has_metrics"]?.bool == true),
                                        "has_splits": .bool(activity["has_splits"]?.bool == true),
                                        "metric_definitions": activity["metric_definitions"] ?? [],
                                        "split_definitions": activity["split_definitions"] ?? []]]
        }
        let rounds = (1...max(1, count)).map { number in
            round(slots: slots, roundId: CircuitIds.initialRoundId(run: runId, roundNumber: number), number: number, tags: [])
        }
        let run: JSONValue = [
            "id": .string(runId), "root_id": .string(rootId), "session_id": .string(sessionId),
            "circuit_definition_id": definition["id"] ?? .null, "source_version": definition["version"] ?? .null,
            "name": definition["name"] ?? "Circuit", "description": definition["description"] ?? "", "round_count": .number(Double(rounds.count)),
            "prescription": prescription ?? .null, "status": "planned", "time_start": .null, "time_stop": .null, "duration_seconds": .null,
            "is_paused": false, "last_paused_at": .null, "total_paused_seconds": 0, "completed_at": .null,
            "created_at": .string(at), "updated_at": .string(at), "tags": [], "slots": .array(slots), "rounds": .array(rounds),
        ]
        let instance = { (id: String, slot: JSONValue?) in
            SessionOps.placeholder(id: id, sessionId: sessionId,
                                   definition: ["id": slot?["activity_definition_id"] ?? .null, "name": slot?["activity_name"] ?? "Activity",
                                                "has_sets": slot?["has_sets"] ?? false, "has_metrics": slot?["has_metrics"] ?? false],
                                   groupName: nil, at: at)
        }
        let instances = slots.compactMap { slot in slot["activity_instance_id"]?.string.map { instance($0, slot) } }
            + rounds.flatMap { round in
                (round["members"]?.array ?? []).compactMap { member -> JSONValue? in
                    guard member["activity_set_id"]?.isNull != false, let id = member["activity_instance_id"]?.string else { return nil }
                    return instance(id, slots.first { $0["id"] == member["circuit_run_slot_id"] })
                }
            }
        let creates = [runId] + slots.flatMap { [$0["id"]?.string, $0["activity_instance_id"]?.string].compactMap { $0 } }
            + rounds.flatMap(roundIds)
        return (run, instances, creates)
    }

    public static func create(rootId: String, session: JSONValue, definition: JSONValue, sectionIndex: Int, itemIndex: Int? = nil,
                              runId: String = RecordOps.newId(), at: String = SessionOps.now()) -> OpDraft {
        let sessionId = session["id"]?.string ?? ""
        let (run, instances, creates) = placeholderRun(rootId: rootId, sessionId: sessionId, definition: definition, runId: runId, at: at)
        let items = SessionOps.sessionData + [.key("sections"), .index(sectionIndex), .key("items")]
        var body: [String: JSONValue] = ["id": .string(runId), "circuit_definition_id": definition["id"] ?? .null,
                                         "section_index": .number(Double(sectionIndex))]
        if let itemIndex { body["item_index"] = .number(Double(itemIndex)) }
        return OpDraft(scope: sessionId, kind: "session.circuit.create", method: "POST", path: "\(rootId)/sessions/\(sessionId)/circuit-runs",
                       body: .object(body),
                       effects: [SessionOps.effect(session, instances.map { .upsert([.key("activity_instances")], $0) } + [
                           .upsertBy(items, key: "circuit_run_id", value: ["type": "circuit", "circuit_run_id": .string(runId), "circuit": run],
                                     index: itemIndex)])],
                       creates: creates)
    }

    static func normalized(_ name: String?) -> String {
        (name ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    /// applyTagChange: a run- or round-scope tag added (as a pending chip) or removed, matched by its
    /// catalog id or else its name. `replaces`: catalog ids of the single-select siblings the server drops for it.
    static func applyTag(_ tags: [JSONValue], data: JSONValue, replaces: [String] = []) -> [JSONValue] {
        let matches = { (tag: JSONValue) -> Bool in
            if let id = data["definition_id"]?.string { return tag["definition_id"]?.string == id }
            return normalized(tag["name"]?.string) == normalized(data["name"]?.string)
        }
        if data["assigned"]?.bool == false { return tags.filter { !matches($0) } }
        if tags.contains(where: matches) { return tags }
        let key = data["definition_id"]?.string ?? normalized(data["name"]?.string)
        let kept = tags.filter { !replaces.contains($0["definition_id"]?.string ?? "") }
        return kept + [["id": .string("pending-\(key)"), "definition_id": data["definition_id"] ?? .null, "name": data["name"] ?? "",
                        "color": data["color"].nonNull ?? .null, "sort_order": .number(Double(kept.count))]]
    }

    /// Tags a whole run, or one round.
    public static func tag(rootId: String, session: JSONValue, runId: String, roundId: String? = nil, data: JSONValue,
                           replaces: [String] = []) -> OpDraft? {
        guard var run = run(session, runId)?.object else { return nil }
        if let roundId {
            run["rounds"] = .array((run["rounds"]?.array ?? []).map { round in
                guard round["id"]?.string == roundId else { return round }
                var row = round.object ?? [:]
                row["tags"] = .array(applyTag(round["tags"]?.array ?? [], data: data, replaces: replaces))
                return .object(row)
            })
        } else {
            run["tags"] = .array(applyTag(run["tags"]?.array ?? [], data: data, replaces: replaces))
        }
        let base = "\(rootId)/circuit-runs/\(runId)"
        return draft(session, kind: "session.circuit.tag", method: "PATCH", path: roundId.map { "\(base)/rounds/\($0)/tags" } ?? "\(base)/tags",
                     body: data, run: .object(run), runId: runId, entityIds: [runId] + (roundId.map { [$0] } ?? []))
    }

    /// Removing a round renumbers the rest, as the server does.
    public static func removeRound(rootId: String, session: JSONValue, runId: String, roundId: String) -> OpDraft? {
        guard var run = run(session, runId)?.object else { return nil }
        let rounds = (run["rounds"]?.array ?? []).filter { $0["id"]?.string != roundId }
            .sorted { ($0["round_number"]?.number ?? 0) < ($1["round_number"]?.number ?? 0) }
            .enumerated().map { index, round -> JSONValue in
                var row = round.object ?? [:]
                row["round_number"] = .number(Double(index + 1))
                return .object(row)
            }
        run["rounds"] = .array(rounds)
        run["round_count"] = .number(Double(rounds.count))
        return draft(session, kind: "session.circuit.round.remove", method: "DELETE", path: "\(rootId)/circuit-runs/\(runId)/rounds/\(roundId)",
                     run: .object(run), runId: runId, entityIds: [runId, roundId], supersedes: [roundId])
    }

    static func mapMembers(_ run: [String: JSONValue], _ change: (JSONValue, JSONValue) -> JSONValue) -> [String: JSONValue] {
        var next = run
        next["rounds"] = .array((run["rounds"]?.array ?? []).map { round in
            var row = round.object ?? [:]
            row["members"] = .array((round["members"]?.array ?? []).map { change(round, $0) })
            return .object(row)
        })
        return next
    }

    /// A member's metrics, coalescing with an unsent save of the same member.
    public static func memberMetrics(rootId: String, session: JSONValue, runId: String, memberId: String, metrics: [JSONValue]) -> OpDraft? {
        guard let run = run(session, runId)?.object else { return nil }
        let roundId = (run["rounds"]?.array ?? []).first { ($0["members"]?.array ?? []).contains { $0["id"]?.string == memberId } }?["id"]?.string
        let shown: [JSONValue] = metrics.map { metric in
            var row = metric.object ?? [:]
            row["metric_definition_id"] = row["metric_definition_id"] ?? row["metric_id"] ?? .null
            row["split_id"] = row["split_id"] ?? .null
            return .object(row)
        }
        let next = mapMembers(run) { _, member in
            guard member["id"]?.string == memberId else { return member }
            var row = member.object ?? [:]
            row["metrics"] = .array(shown)
            return .object(row)
        }
        return draft(session, kind: "session.circuit.member", method: "PATCH", path: "\(rootId)/circuit-runs/\(runId)/members/\(memberId)/metrics",
                     body: ["metrics": .array(metrics)], run: .object(next), runId: runId,
                     entityIds: [runId, memberId] + (roundId.map { [$0] } ?? []), coalesceKey: "circuit-member:\(memberId)")
    }

    static func metricKey(_ metric: JSONValue) -> String {
        "\((metric["metric_definition_id"] ?? metric["metric_id"])?.string ?? "")|\((metric["split_id"].nonNull ?? metric["split_definition_id"])?.string ?? "")"
    }

    /// cascadeMemberMetric: this member's value into the same slot's empty entry in every later round.
    public static func cascade(rootId: String, session: JSONValue, runId: String, memberId: String, metricId: String, splitId: String?) -> OpDraft? {
        guard let run = run(session, runId)?.object else { return nil }
        let rounds = run["rounds"]?.array ?? []
        guard let source = rounds.first(where: { ($0["members"]?.array ?? []).contains { $0["id"]?.string == memberId } }),
              let member = source["members"]?.array?.first(where: { $0["id"]?.string == memberId }) else { return nil }
        let key = "\(metricId)|\(splitId ?? "")"
        guard var value = (member["metrics"]?.array ?? []).first(where: { metricKey($0) == key })?.object else { return nil }
        value.removeValue(forKey: "id")
        let sourceNumber = source["round_number"]?.number ?? 0
        let next = mapMembers(run) { round, candidate in
            guard (round["round_number"]?.number ?? 0) > sourceNumber, candidate["circuit_run_slot_id"] == member["circuit_run_slot_id"],
                  !(candidate["metrics"]?.array ?? []).contains(where: { metricKey($0) == key }) else { return candidate }
            var row = candidate.object ?? [:]
            row["metrics"] = .array((candidate["metrics"]?.array ?? []) + [.object(value)])
            return .object(row)
        }
        var body: [String: JSONValue] = ["metric_id": .string(metricId)]
        if let splitId { body["split_id"] = .string(splitId) }
        return draft(session, kind: "session.circuit.cascade", method: "POST",
                     path: "\(rootId)/circuit-runs/\(runId)/members/\(memberId)/metrics/cascade", body: .object(body),
                     run: .object(next), runId: runId, entityIds: [runId, memberId])
    }
}
