import FractalAPI

/// What a queued change does to the records it touches, so the app shows it before the server has it.
///
/// Every edit is idempotent (set a value, remove one, upsert an array element by its `id`), because a
/// change stays laid over the mirror until the feed has caught up with it, and by then the record may
/// already include it.
public struct Effect: Sendable, Hashable, Codable {
    public var type: String
    public var id: String
    public var rootId: String?
    public var edits: [Edit]

    public init(type: String, id: String, rootId: String?, edits: [Edit]) {
        self.type = type
        self.id = id
        self.rootId = rootId
        self.edits = edits
    }
}

public enum PathStep: Sendable, Hashable, Codable {
    /// An object's field.
    case key(String)
    /// The element of an array whose `id` is this.
    case id(String)
    /// Every element of an array whose `field` is this value (a session's section items carry an
    /// instance or circuit run by `activity_instance_id` / `circuit_run_id`, not an `id`).
    case match(String, String)
    /// Every element of an array (a session's sections have no ids).
    case all
    /// The array element at this position (one section of a session).
    case index(Int)
}

public enum Edit: Sendable, Hashable, Codable {
    /// The whole entity (a create).
    case replace(JSONValue)
    /// The entity is gone.
    case delete
    /// Sets the value at the path, making objects along the way.
    case set([PathStep], JSONValue)
    /// Removes the field or array element at the path.
    case remove([PathStep])
    /// Into the array at the path: replaces the element with the value's `id`, or appends it.
    case upsert([PathStep], JSONValue)
    /// Into the array at the path: replaces the element whose `key` matches the value's, or inserts the
    /// value at `index` (appends when nil or past the end).
    case upsertBy([PathStep], key: String, value: JSONValue, index: Int?)
}

extension Effect {
    /// The entity after this effect; nil when it is deleted (or was never there and isn't created).
    public func apply(to entity: JSONValue?) -> JSONValue? {
        edits.reduce(entity) { current, edit in edit.apply(to: current) }
    }
}

extension Edit {
    func apply(to entity: JSONValue?) -> JSONValue? {
        switch self {
        case .replace(let value): return value
        case .delete: return nil
        case .set(let path, let value):
            guard let entity else { return nil }
            return entity.setting(path[...], to: value)
        case .remove(let path):
            guard let entity else { return nil }
            return entity.removing(path[...])
        case .upsert(let path, let value):
            guard let entity else { return nil }
            return entity.updating(path[...]) { array in
                var items = array?.array ?? []
                let id = value["id"]
                if let id, let index = items.firstIndex(where: { $0["id"] == id }) {
                    items[index] = value
                } else {
                    items.append(value)
                }
                return .array(items)
            }
        case .upsertBy(let path, let key, let value, let index):
            guard let entity else { return nil }
            return entity.updating(path[...]) { array in
                var items = array?.array ?? []
                let match = value[key]
                if let match, !match.isNull, let found = items.firstIndex(where: { $0[key] == match }) {
                    items[found] = value
                } else {
                    items.insert(value, at: min(max(index ?? items.count, 0), items.count))
                }
                return .array(items)
            }
        }
    }
}

extension JSONValue {
    func setting(_ path: ArraySlice<PathStep>, to value: JSONValue) -> JSONValue {
        updating(path) { _ in value }
    }

    func removing(_ path: ArraySlice<PathStep>) -> JSONValue {
        guard let last = path.last else { return self }
        return updating(path.dropLast()) { container in
            switch (container, last) {
            case (.object(var fields)?, .key(let key)):
                fields.removeValue(forKey: key)
                return .object(fields)
            case (.array(let items)?, .id(let id)):
                return .array(items.filter { $0["id"]?.string != id })
            case (.array(let items)?, .match(let field, let value)):
                return .array(items.filter { $0[field]?.string != value })
            case (let other, _):
                return other ?? .null
            }
        }
    }

    /// Replaces the value at `path` with `change(current)`. A missing object field is created; a missing
    /// array element leaves the value as it was (the element was removed elsewhere).
    func updating(_ path: ArraySlice<PathStep>, _ change: (JSONValue?) -> JSONValue) -> JSONValue {
        guard let step = path.first else { return change(self) }
        let rest = path.dropFirst()
        switch (self, step) {
        case (.object(var fields), .key(let key)):
            fields[key] = rest.isEmpty ? change(fields[key]) : (fields[key] ?? .object([:])).updating(rest, change)
            return .object(fields)
        case (.null, .key):
            return JSONValue.object([:]).updating(path, change)
        case (.array(var items), .id(let id)):
            guard let index = items.firstIndex(where: { $0["id"]?.string == id }) else { return self }
            items[index] = rest.isEmpty ? change(items[index]) : items[index].updating(rest, change)
            return .array(items)
        case (.array(let items), .match(let field, let value)):
            return .array(items.map { item in
                guard item[field]?.string == value else { return item }
                return rest.isEmpty ? change(item) : item.updating(rest, change)
            })
        case (.array(var items), .index(let index)):
            guard items.indices.contains(index) else { return self }
            items[index] = rest.isEmpty ? change(items[index]) : items[index].updating(rest, change)
            return .array(items)
        case (.array(let items), .all):
            return .array(items.map { rest.isEmpty ? change($0) : $0.updating(rest, change) })
        default:
            return self
        }
    }
}
