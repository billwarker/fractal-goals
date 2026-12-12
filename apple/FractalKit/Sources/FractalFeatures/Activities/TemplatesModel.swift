import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// pages/CreateSessionTemplate.jsx (Manage Session Templates): the fractal's templates sorted as chosen,
/// archived ones folded away; the builder. Templates come from this phone's copy, with usage stats
/// from the server; creating and editing are queued as the web queues them, so they work offline.
@MainActor
@Observable
public final class TemplatesModel {
    public let rootId: String
    public private(set) var stored: [JSONValue] = []
    public private(set) var activities: [JSONValue] = []
    public private(set) var groups: [JSONValue] = []
    public private(set) var loaded = false
    public let server: CachedRead
    public let circuits: CachedRead
    public let tagCatalog: CachedRead
    public var sort: String {
        didSet { UserDefaults.standard.set(sort, forKey: "sessionTemplateSort:\(rootId)") }
    }
    let app: AppModel

    public static let sorts: [(value: String, label: String)] = [
        ("recentlyUsed", "Recently used"), ("recentlyUpdated", "Recently updated"), ("mostUsed", "Most used"), ("name", "Name A-Z"),
    ]

    public init(app: AppModel, rootId: String) {
        self.app = app
        self.rootId = rootId
        server = CachedRead(app: app, path: "\(rootId)/session-templates")
        circuits = CachedRead(app: app, path: "\(rootId)/circuits")
        tagCatalog = CachedRead(app: app, path: "\(rootId)/activity-tags", query: ["include_archived": "true"])
        sort = UserDefaults.standard.string(forKey: "sessionTemplateSort:\(rootId)") ?? "recentlyUsed"
    }

    public func observe() async {
        async let reads: Void = refresh()
        async let templates: Void = observe("template") { self.stored = $0; self.loaded = true }
        async let activities: Void = observe("activity") { self.activities = $0 }
        async let groups: Void = observe("activity_group") { self.groups = $0 }
        _ = await (reads, templates, activities, groups)
    }

    private func observe(_ type: String, _ assign: @escaping @MainActor ([JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(type, rootId: rootId) { assign(entities.map(\.data)) }
        } catch {}
    }

    public func refresh() async {
        async let server: Void = server.load()
        async let circuits: Void = circuits.load()
        async let tagCatalog: Void = tagCatalog.load()
        _ = await (server, circuits, tagCatalog)
    }

    /// This phone's templates, with the server's stats and program use where it has them.
    public var templates: [JSONValue] {
        let fromServer = Dictionary((server.value?.array ?? []).compactMap { item in item["id"]?.string.map { ($0, item) } },
                                    uniquingKeysWith: { first, _ in first })
        return stored.map { template in
            guard let id = template["id"]?.string, let extra = fromServer[id], var object = template.object else { return template }
            for key in ["stats", "is_used_in_active_program", "is_effectively_active"] { object[key] = extra[key] ?? object[key] }
            return .object(object)
        }
    }

    /// getTemplateSortTimestamp: last used, else last updated.
    nonisolated static func usedAt(_ template: JSONValue) -> String {
        template["stats"]?["last_used_at"]?.string ?? template["updated_at"]?.string ?? template["created_at"]?.string ?? ""
    }

    public nonisolated static func sorted(_ templates: [JSONValue], by sort: String) -> [JSONValue] {
        templates.sorted { a, b in
            switch sort {
            case "name": return (a["name"]?.string ?? "").localizedCompare(b["name"]?.string ?? "") == .orderedAscending
            case "recentlyUpdated":
                return (a["updated_at"]?.string ?? a["created_at"]?.string ?? "") > (b["updated_at"]?.string ?? b["created_at"]?.string ?? "")
            case "mostUsed": return (a["stats"]?["usage_count"]?.number ?? 0) > (b["stats"]?["usage_count"]?.number ?? 0)
            default: return usedAt(a) > usedAt(b)
            }
        }
    }

    /// Shown templates, then archived ones (an archived template a running program uses stays shown).
    public var sections: (active: [JSONValue], archived: [JSONValue]) {
        let all = Self.sorted(templates, by: sort)
        let archived = { (t: JSONValue) in t["is_archived"]?.bool == true && t["is_used_in_active_program"]?.bool != true }
        return (all.filter { !archived($0) }, all.filter(archived))
    }

    public var circuitList: [JSONValue] { (circuits.value?.array ?? []).filter { $0["archived"]?.bool != true } }

    // MARK: Writes

    public func save(template: JSONValue?, name: String, description: String, data: JSONValue) async throws {
        let fields: [String: JSONValue] = ["name": .string(name), "description": .string(description), "template_data": data]
        if let id = template?["id"]?.string {
            var updates = fields
            if let revision = template?["revision"], !revision.isNull { updates["expected_revision"] = revision }
            _ = try await app.submit(RecordOps.templateUpdate(rootId: rootId, templateId: id, updates: updates))
        } else {
            _ = try await app.submit(RecordOps.templateCreate(rootId: rootId, fields: fields))
        }
    }

    public func setArchived(_ template: JSONValue, _ archived: Bool) async throws {
        guard let id = template["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/session-templates/\(id)", body: ["is_archived": .bool(archived)])
        await server.load()
    }

    public func delete(_ template: JSONValue) async throws {
        guard let id = template["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "DELETE", "\(rootId)/session-templates/\(id)")
        await server.load()
    }
}

/// TemplateBuilderModal's template (templateBuilderState.js and templateBuilderItems.js): sections with
/// their items; saved as `template_data`.
public struct TemplateDraft: Equatable, Sendable {
    public struct Section: Equatable, Sendable {
        public var fields: [String: JSONValue]
        public var items: [JSONValue]

        public init(fields: [String: JSONValue], items: [JSONValue]) {
            self.fields = fields
            self.items = items
        }

        public var name: String { fields["name"]?.string ?? "" }
        public var minutes: Int { Int(fields["duration_minutes"]?.number ?? 0) }
    }

    public static let defaultColor = SessionTime.defaultTemplateColor

    public var name = ""
    public var description = ""
    public var color = TemplateDraft.defaultColor
    public var sections: [Section] = []

    public init() {}

    /// From a stored template; a copy is named "… (Copy)".
    public init(_ template: JSONValue, copy: Bool = false) {
        name = copy ? "\(template["name"]?.string ?? "") (Copy)" : template["name"]?.string ?? ""
        description = template["description"]?.string ?? ""
        let data = template["template_data"]
        color = data?["template_color"]?.string ?? template["template_color"]?.string ?? Self.defaultColor
        sections = (data?["sections"]?.array ?? []).map { section in
            var fields = section.object ?? [:]
            let items = fields.removeValue(forKey: "items")?.array ?? fields.removeValue(forKey: "activities")?.array
                ?? fields.removeValue(forKey: "exercises")?.array ?? []
            return Section(fields: fields, items: items.map(Self.normalize))
        }
    }

    /// normalizeTemplateItem's stored side: legacy rows become `{type, activity_definition_id}`.
    static func normalize(_ item: JSONValue) -> JSONValue {
        var object = item.object ?? [:]
        if object["type"]?.string == "circuit" || object["circuit_definition_id"].present != nil {
            object["type"] = "circuit"
        } else {
            object["type"] = "activity"
            object["activity_definition_id"] = object["activity_definition_id"] ?? object["activity_id"] ?? object["id"] ?? .null
            object.removeValue(forKey: "activity_id")
        }
        return .object(object)
    }

    public var totalMinutes: Int { sections.reduce(0) { $0 + $1.minutes } }

    /// validateTemplate.
    public var problem: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Template name is required" }
        return sections.isEmpty ? "Add at least one section to the template." : nil
    }

    /// validateSectionDraft: a name, and a whole number of minutes (10 when unreadable).
    public static func sectionDuration(name: String, minutes: String) -> Result<Int, ActivityDraft.DraftError> {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return .failure(.init(message: "Section name is required")) }
        let duration = Int(minutes.trimmingCharacters(in: .whitespaces)) ?? 10
        return duration < 1 ? .failure(.init(message: "Duration must be at least 1 minute")) : .success(duration == 0 ? 10 : duration)
    }

    /// An activity or circuit added to a section, keyed so its plan stays attached through reorders.
    public mutating func add(_ entry: JSONValue, toSection index: Int, key: String = UUID().uuidString.lowercased()) {
        guard sections.indices.contains(index) else { return }
        let item: JSONValue = entry["circuit_definition_id"].present != nil || entry["slots"] != nil
            ? ["type": "circuit", "circuit_definition_id": entry["circuit_definition_id"] ?? entry["id"] ?? .null, "item_key": .string(key)]
            : ["type": "activity", "activity_definition_id": entry["id"] ?? .null, "name": entry["name"] ?? "", "item_key": .string(key)]
        sections[index].items.append(item)
    }

    public mutating func moveSection(_ index: Int, up: Bool) {
        let target = up ? index - 1 : index + 1
        guard sections.indices.contains(index), sections.indices.contains(target) else { return }
        sections.swapAt(index, target)
    }

    public mutating func moveItem(section: Int, item: Int, up: Bool) {
        let target = up ? item - 1 : item + 1
        guard sections.indices.contains(section), sections[section].items.indices.contains(item),
              sections[section].items.indices.contains(target) else { return }
        sections[section].items.swapAt(item, target)
    }

    /// buildTemplateData: sections with their items, the colour and the total minutes.
    public var data: JSONValue {
        [
            "template_color": .string(color),
            "sections": .array(sections.map { section in
                var fields = section.fields
                fields["items"] = .array(section.items.map { item in
                    var object = item.object ?? [:]
                    for key in ["item_type", "activity_id", "type_label"] { object.removeValue(forKey: key) }
                    if object["type"]?.string == "circuit" { object.removeValue(forKey: "name") }
                    return .object(object)
                })
                return .object(fields)
            }),
            "total_duration_minutes": .number(Double(totalMinutes)),
        ]
    }
}
