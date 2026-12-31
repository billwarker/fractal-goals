import FractalAPI
import Foundation

/// client/src/utils/loggedSessionPlan.js: what a logged session recorded, in a plan's shape, for the Days tab's
/// completed-session card. An activity is `{ type, activity_definition_id, name, prescription }`; a circuit is
/// `{ type, name, slots: { id, activity_definition_id, name, definition }[], prescription }`, its rounds keyed by run slot.
public enum LoggedSessionPlan {
    public static func sections(_ session: JSONValue?) -> [JSONValue] {
        (session?["attributes"]?["session_data"]?["sections"]?.array ?? []).map { section in
            ["name": section["name"] ?? .null, "items": .array(items(section))]
        }
    }

    /// sessionSectionItems: the hydrated typed items, or the older list of exercises.
    static func items(_ section: JSONValue) -> [JSONValue] {
        let typed = section["items"]?.array ?? []
        guard typed.contains(where: { $0["activity"].present != nil || $0["circuit"].present != nil }) else {
            return (section["exercises"]?.array ?? []).map(activity)
        }
        return typed.compactMap { item in
            switch item["type"]?.string {
            case "circuit": item["circuit"].present.map(circuit)
            case "activity": item["activity"].present.map(activity)
            default: nil
            }
        }
    }

    static func activity(_ logged: JSONValue) -> JSONValue {
        let sets: [JSONValue] = (logged["sets"]?.array ?? []).map { set in
            ["metrics": set["metrics"] ?? [], "notes": set["notes"] ?? .null, "tags": ids(set["tags"], "id")]
        }
        return ["type": "activity",
                "activity_definition_id": logged["activity_id"].present ?? logged["activity_definition_id"] ?? .null,
                "name": logged["name"] ?? .null,
                "prescription": Prescription.normalize([
                    "tags": ids(logged["tags"], "id"), "sets": .array(sets), "metrics": logged["metrics"] ?? [],
                    "notes": logged["notes"] ?? .null, "duration_seconds": logged["duration_seconds"] ?? .null,
                ]) ?? .null]
    }

    static func circuit(_ run: JSONValue) -> JSONValue {
        let slots = sorted(run["slots"], by: "sort_order").map { slot -> JSONValue in
            var definition = slot["activity_schema"]?.object ?? [:]
            definition["id"] = slot["activity_definition_id"] ?? .null
            definition["name"] = slot["activity_name"] ?? .null
            return ["id": slot["id"] ?? .null, "activity_definition_id": slot["activity_definition_id"] ?? .null,
                    "name": slot["activity_name"] ?? .null, "definition": .object(definition)]
        }
        let rounds = sorted(run["rounds"], by: "round_number").map { round -> JSONValue in
            let members = round["members"]?.array ?? []
            return ["notes": .null, "tags": ids(round["tags"], "definition_id"), "slots": .array(slots.map { slot in
                ["slot_id": slot["id"] ?? .null,
                 "metrics": members.first { $0["circuit_run_slot_id"] == slot["id"] }?["metrics"] ?? []]
            })]
        }
        return ["type": "circuit", "name": run["name"] ?? .null, "slots": .array(slots),
                "prescription": Prescription.normalize(["rounds": .array(rounds), "duration_seconds": run["duration_seconds"] ?? .null]) ?? .null]
    }

    private static func ids(_ tags: JSONValue?, _ key: String) -> JSONValue {
        .array((tags?.array ?? []).compactMap { $0[key]?.string }.map(JSONValue.string))
    }

    private static func sorted(_ rows: JSONValue?, by key: String) -> [JSONValue] {
        (rows?.array ?? []).enumerated()
            .sorted { ($0.element[key]?.number ?? 0, $0.offset) < ($1.element[key]?.number ?? 0, $1.offset) }.map(\.element)
    }
}

@MainActor
extension ProgramCalendarModel {
    /// GET /sessions/{id}: a day's logged session, with what it recorded.
    public func makeLoggedSession(_ sessionId: String) -> CachedRead { CachedRead(app: app, path: "\(rootId)/sessions/\(sessionId)") }
}
