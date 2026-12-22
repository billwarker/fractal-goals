import FractalAPI
import Foundation

/// Writes to a fractal's goals and notes, as client/src/offline/recordOps.js queues them: the same
/// kinds, requests and bodies. One queue per fractal, so a goal created offline reaches the server
/// before its notes.
public enum RecordOps {
    public static func scope(_ rootId: String) -> String { "fractal:\(rootId)" }

    /// The server's MERGE_FIELDS for goals (services/sync_merge_service.py).
    static let goalMergeFields = ["name", "description", "deadline"]

    public static func newId() -> String { UUID().uuidString.lowercased() }

    public static func now() -> String { ISO8601.format(Date()) }

    public static func iso(_ date: Date) -> String { ISO8601.format(date) }

    /// The whole new goal in one change: its fields, its links (`activity_ids`, `group_ids`) and its place in a
    /// `sequence`, so it is saved with everything chosen or not at all.
    public static func goalCreate(rootId: String, id: String = newId(), fields: [String: JSONValue]) -> OpDraft {
        var body = fields
        body["id"] = .string(id)
        let parentId = fields["parent_id"] ?? .null
        let placeholder: JSONValue = [
            "id": .string(id), "name": fields["name"] ?? "", "type": fields["type"] ?? .null,
            "description": fields["description"] ?? "", "deadline": fields["deadline"] ?? .null,
            "started_at": fields["started_at"] ?? .null, "completed": false, "paused": false,
            "completion_condition": fields["completion_condition"] ?? "manual", "condition": .null, "children": [],
            "attributes": ["parent_id": parentId, "root_id": .string(rootId), "associated_activity_ids": fields["activity_ids"] ?? [],
                           "associated_activity_group_ids": fields["group_ids"] ?? [],
                           "inherit_parent_activities": fields["inherit_parent_activities"] ?? false],
        ]
        return OpDraft(scope: scope(rootId), kind: "record.goal.create", method: "POST", path: "\(rootId)/goals",
                       body: .object(body),
                       effects: [Effect(type: "goal", id: id, rootId: rootId, edits: [.replace(placeholder)])],
                       creates: [id])
    }

    /// What an edit really changes: a field resent unchanged would later undo another device's change.
    /// Nil when nothing changed. `base` is the goal as it was when the edit began.
    public static func goalUpdate(rootId: String, goal base: JSONValue, updates: [String: JSONValue],
                                  editedAt: String = now()) -> OpDraft? {
        let value = { (field: String) in base[field] ?? base["attributes"]?[field] ?? .null }
        let day = { (value: JSONValue) -> JSONValue in
            value.string.map { .string(String($0.prefix(10))) } ?? value
        }
        let unchanged: (String, JSONValue) -> Bool = { field, incoming in
            switch field {
            case "description": (incoming.string ?? "") == (value(field).string ?? "")
            case "deadline", "started_at": day(incoming) == day(value(field))
            case "review_disabled": incoming == (value(field).isNull ? false : value(field))
            default: incoming == value(field)
            }
        }
        var changed = updates.filter { !unchanged($0.key, $0.value) }
        // These belong together: the server reads each pair as one setting.
        for pair in [["completion_condition", "condition"], ["review_cadence_value", "review_cadence_unit"]]
        where pair.contains(where: { changed[$0] != nil }) {
            for field in pair { if let update = updates[field] { changed[field] = update } }
        }
        guard !changed.isEmpty, let goalId = base["id"]?.string else { return nil }
        let held = goalMergeFields.filter { changed[$0] != nil && base[$0] != nil }
        var body = changed
        body["_base"] = .object(Dictionary(uniqueKeysWithValues: held.map { ($0, base[$0]!) }))
        body["_edited_at"] = .string(editedAt)
        return OpDraft(scope: scope(rootId), kind: "record.goal.update", method: "PUT", path: "\(rootId)/goals/\(goalId)",
                       body: .object(body),
                       effects: [Effect(type: "goal", id: goalId, rootId: rootId,
                                        edits: changed.sorted { $0.key < $1.key }.map { .set([.key($0.key)], $0.value) })],
                       entityIds: [goalId])
    }

    public static func noteCreate(rootId: String, id: String = newId(), fields: [String: JSONValue],
                                  at createdAt: String = now()) -> OpDraft {
        var body = fields
        body["id"] = .string(id)
        let context = fields["context_type"]?.string
        var placeholder: [String: JSONValue] = [
            "id": .string(id), "root_id": .string(rootId), "attachments": fields["attachments"] ?? [],
            "context_type": fields["context_type"] ?? .null, "context_id": fields["context_id"] ?? .null,
            "content": fields["content"] ?? "", "note_kind": fields["note_kind"] ?? .null,
            "note_category": FractalDomainBridge.noteCategory(context).map(JSONValue.string) ?? .null,
            "created_at": .string(createdAt), "updated_at": .string(createdAt), "pinned_at": .null,
        ]
        for key in ["session_id", "activity_instance_id", "activity_definition_id", "activity_set_id", "goal_id"] {
            placeholder[key] = fields[key] ?? .null
        }
        return OpDraft(scope: scope(rootId), kind: "record.note.create", method: "POST", path: "\(rootId)/notes",
                       body: .object(body),
                       effects: [Effect(type: "note", id: id, rootId: rootId, edits: [.replace(.object(placeholder))])],
                       creates: [id])
    }

    public static func noteUpdate(rootId: String, note: JSONValue, content: String, editedAt: String = now()) -> OpDraft? {
        guard let noteId = note["id"]?.string else { return nil }
        var body: [String: JSONValue] = ["content": .string(content), "_edited_at": .string(editedAt)]
        if let held = note["content"] { body["_base"] = ["content": held] }
        return OpDraft(scope: scope(rootId), kind: "record.note.update", method: "PUT", path: "\(rootId)/notes/\(noteId)",
                       body: .object(body),
                       effects: [Effect(type: "note", id: noteId, rootId: rootId,
                                        edits: [.set([.key("content")], .string(content))])],
                       entityIds: [noteId])
    }

    public static func noteDelete(rootId: String, noteId: String) -> OpDraft {
        OpDraft(scope: scope(rootId), kind: "record.note.delete", method: "DELETE", path: "\(rootId)/notes/\(noteId)",
                effects: [Effect(type: "note", id: noteId, rootId: rootId, edits: [.delete])],
                entityIds: [noteId], supersedes: [noteId])
    }

    /// queueTemplateCreate: the template shows at once with the server's defaults.
    public static func templateCreate(rootId: String, id: String = newId(), fields: [String: JSONValue], at createdAt: String = now()) -> OpDraft {
        var body = fields
        body["id"] = .string(id)
        var placeholder: [String: JSONValue] = [
            "id": .string(id), "root_id": .string(rootId), "revision": 1, "is_archived": false, "archived_at": .null,
            "is_effectively_active": true, "is_used_in_active_program": false, "created_at": .string(createdAt),
            "updated_at": .string(createdAt), "stats": [:], "goals": [], "description": "",
        ]
        placeholder.merge(fields) { $1 }
        return OpDraft(scope: scope(rootId), kind: "record.template.create", method: "POST", path: "\(rootId)/session-templates",
                       body: .object(body),
                       effects: [Effect(type: "template", id: id, rootId: rootId, edits: [.replace(.object(placeholder))])],
                       creates: [id])
    }

    /// queueTemplateUpdate: `expected_revision` has the server refuse it, for review, when another
    /// device changed the template meanwhile; a newer unsent save replaces this one.
    public static func templateUpdate(rootId: String, templateId: String, updates: [String: JSONValue],
                                      editedAt: String = now()) -> OpDraft {
        var body = updates
        body["_edited_at"] = .string(editedAt)
        return OpDraft(scope: scope(rootId), kind: "record.template.update", method: "PUT",
                       path: "\(rootId)/session-templates/\(templateId)", body: .object(body),
                       effects: [Effect(type: "template", id: templateId, rootId: rootId,
                                        edits: updates.filter { $0.key != "expected_revision" }.sorted { $0.key < $1.key }
                                            .map { .set([.key($0.key)], $0.value) })],
                       entityIds: [templateId], coalesceKey: "template:\(templateId)")
    }
}
