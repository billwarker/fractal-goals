import FractalAPI
import Foundation

/// client/src/utils/prescriptionModel.js: planned values on a plan item, as
/// `{ schema: 1, notes?, tags?, duration_seconds?, metrics?: Entry[], sets?: { metrics: Entry[], notes?, tags? }[] }`
/// with `Entry = { metric_id, split_id, value }`; a circuit has `rounds?: { slots: { slot_id, metrics, tags? }[], notes?, tags? }[]`. Empty parts drop away; nothing planned is nil.
public enum Prescription {
    public static let maxSets = 50
    public static let maxRounds = 100
    public static let maxDurationSeconds: Double = 24 * 60 * 60

    /// A value to plan or show: a metric, for one split when the activity has them.
    public struct Column: Identifiable, Sendable {
        public let metric: JSONValue
        public let splitId: String?
        public let label: String
        public var metricId: String { metric["id"]?.string ?? "" }
        public var id: String { splitId.map { "\($0):\(metricId)" } ?? metricId }
    }

    /// getPrescriptionColumns: one column per metric, or per split × metric for split activities.
    public static func columns(_ definition: JSONValue?) -> [Column] {
        let metrics = (definition?["metric_definitions"]?.array ?? []).filter { $0["is_active"]?.bool != false }
        let hasSplits = definition?["has_splits"]?.bool == true
        let splits = (hasSplits ? definition?["split_definitions"]?.array ?? [] : []).enumerated()
            .sorted { ($0.element["order"]?.number ?? 0, $0.offset) < ($1.element["order"]?.number ?? 0, $1.offset) }.map(\.element)
        func name(_ value: JSONValue) -> String { value["name"]?.string ?? "" }
        guard !splits.isEmpty else { return metrics.map { Column(metric: $0, splitId: nil, label: name($0)) } }
        return splits.flatMap { split in
            metrics.map { Column(metric: $0, splitId: split["id"]?.string, label: "\(name(split)) \(name($0))") }
        }
    }

    static func clean(_ note: JSONValue?) -> JSONValue? {
        guard let text = note?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return .string(text)
    }

    static func cleanTags(_ tags: JSONValue?) -> [JSONValue] {
        var seen = Set<String>()
        return (tags?.array ?? []).compactMap(\.string).filter { !$0.isEmpty && seen.insert($0).inserted }.map(JSONValue.string)
    }

    /// normalizePrescription.
    public static func normalize(_ value: JSONValue?) -> JSONValue? {
        guard let value else { return nil }
        let notes = clean(value["notes"])
        let tags = cleanTags(value["tags"])
        let sets: [JSONValue] = (value["sets"]?.array ?? []).map { set in
            var row: [String: JSONValue] = ["metrics": set["metrics"] ?? [], "notes": clean(set["notes"]) ?? .null]
            let setTags = cleanTags(set["tags"])
            if !setTags.isEmpty { row["tags"] = .array(setTags) }
            return .object(row)
        }
        let rounds: [JSONValue] = (value["rounds"]?.array ?? []).map { round in
            var row: [String: JSONValue] = ["notes": clean(round["notes"]) ?? .null]
            row["slots"] = .array((round["slots"]?.array ?? []).compactMap { slot in
                let slotTags = cleanTags(slot["tags"])
                let metrics = slot["metrics"]?.array ?? []
                if metrics.isEmpty && slotTags.isEmpty { return nil }
                var object: [String: JSONValue] = ["slot_id": slot["slot_id"] ?? .null, "metrics": .array(metrics)]
                if !slotTags.isEmpty { object["tags"] = .array(slotTags) }
                return .object(object)
            })
            let roundTags = cleanTags(round["tags"])
            if !roundTags.isEmpty { row["tags"] = .array(roundTags) }
            return .object(row)
        }
        let duration = value["duration_seconds"]?.number.map { $0.rounded() }.flatMap { (1...maxDurationSeconds).contains($0) ? $0 : nil }
        let metrics = value["metrics"]?.array ?? []
        if notes == nil && tags.isEmpty && duration == nil && sets.isEmpty && rounds.isEmpty && metrics.isEmpty { return nil }
        var result: [String: JSONValue] = ["schema": 1]
        if let notes { result["notes"] = notes }
        if !tags.isEmpty { result["tags"] = .array(tags) }
        if let duration { result["duration_seconds"] = .number(duration) }
        if !rounds.isEmpty { result["rounds"] = .array(rounds) }
        if !sets.isEmpty { result["sets"] = .array(sets) } else if !metrics.isEmpty { result["metrics"] = .array(metrics) }
        return .object(result)
    }

    public static func entry(_ entries: [JSONValue], metricId: String, splitId: String?) -> Double? {
        guard let found = entries.first(where: {
            let id = $0["metric_id"]?.string ?? $0["metric_definition_id"]?.string
            let split = $0["split_id"]?.string ?? $0["split_definition_id"]?.string
            return id == metricId && split == splitId
        }) else { return nil }
        return found["value"]?.number ?? found["value"]?.string.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// withAddedRound: a new round repeating the last one's values, not its tags or notes.
    public static func withAddedRound(_ value: JSONValue?) -> JSONValue? {
        var rounds = value?["rounds"]?.array ?? []
        guard rounds.count < maxRounds else { return value }
        let slots = (rounds.last?["slots"]?.array ?? []).map { slot -> JSONValue in
            ["slot_id": slot["slot_id"] ?? .null, "metrics": slot["metrics"] ?? []]
        }
        rounds.append(["slots": .array(slots), "notes": .null])
        return with(value, "rounds", .array(rounds))
    }

    /// withPlannedDuration and withCircuitDuration: how long it should take, in seconds; nil clears it.
    public static func withDuration(_ value: JSONValue?, _ seconds: Double?) -> JSONValue? {
        with(value, "duration_seconds", seconds.map(JSONValue.number) ?? .null)
    }

    /// formatPlannedDuration: as it is typed ("30m", "1h30m", "45s"), or "" without one.
    public static func durationText(_ seconds: Double?) -> String {
        guard let seconds, seconds.rounded() > 0 else { return "" }
        let total = Int(seconds.rounded())
        return [(total / 3600, "h"), (total % 3600 / 60, "m"), (total % 60, "s")]
            .filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined()
    }

    public static func withRemovedRound(_ value: JSONValue?, at index: Int) -> JSONValue? {
        with(value, "rounds", .array((value?["rounds"]?.array ?? []).enumerated().filter { $0.offset != index }.map(\.element)))
    }

    public static func withCircuitRoundValue(_ value: JSONValue?, round index: Int, slotId: String, metricId: String, splitId: String?, to number: Double?) -> JSONValue? {
        var rounds = value?["rounds"]?.array ?? []
        while rounds.count <= index { rounds.append(["slots": []]) }
        var round = rounds[index].object ?? [:]
        var slots = round["slots"]?.array ?? []
        let place = slots.firstIndex { $0["slot_id"]?.string == slotId }
        var slot = place.flatMap { slots[$0].object } ?? ["slot_id": .string(slotId)]
        slot["metrics"] = .array(setting(slot["metrics"]?.array ?? [], metricId: metricId, splitId: splitId, value: number))
        if let place { slots[place] = .object(slot) } else { slots.append(.object(slot)) }
        round["slots"] = .array(slots)
        rounds[index] = .object(round)
        return with(value, "rounds", .array(rounds))
    }

    /// setEntryValue: a blank or unreadable value removes the entry.
    static func setting(_ entries: [JSONValue], metricId: String, splitId: String?, value: Double?) -> [JSONValue] {
        let rest = entries.filter { !($0["metric_id"]?.string == metricId && $0["split_id"]?.string == splitId) }
        guard let value, value.isFinite else { return rest }
        return rest + [["metric_id": .string(metricId), "split_id": splitId.map(JSONValue.string) ?? .null, "value": .number(value)]]
    }

    static func with(_ value: JSONValue?, _ key: String, _ field: JSONValue) -> JSONValue? {
        var object = value?.object ?? [:]
        object[key] = field
        return normalize(.object(object))
    }

    public static func withNotes(_ value: JSONValue?, _ notes: String) -> JSONValue? { with(value, "notes", .string(notes)) }

    public static func withTags(_ value: JSONValue?, _ tagIds: [String]) -> JSONValue? {
        with(value, "tags", .array(tagIds.map(JSONValue.string)))
    }

    public static func withSetNotes(_ value: JSONValue?, set index: Int, _ notes: String) -> JSONValue? {
        var sets = value?["sets"]?.array ?? []
        guard sets.indices.contains(index) else { return value }
        var row = sets[index].object ?? ["metrics": []]
        row["notes"] = .string(notes)
        sets[index] = .object(row)
        return with(value, "sets", .array(sets))
    }

    public static func withSetTags(_ value: JSONValue?, set index: Int, _ tagIds: [String]) -> JSONValue? {
        var sets = value?["sets"]?.array ?? []
        guard sets.indices.contains(index) else { return value }
        var row = sets[index].object ?? ["metrics": []]
        row["tags"] = .array(tagIds.map(JSONValue.string))
        sets[index] = .object(row)
        return with(value, "sets", .array(sets))
    }

    public static func withSetValue(_ value: JSONValue?, set index: Int, metricId: String, splitId: String?, to number: Double?) -> JSONValue? {
        var sets = value?["sets"]?.array ?? []
        while sets.count <= index { sets.append(["metrics": []]) }
        var row = sets[index].object ?? ["metrics": []]
        row["metrics"] = .array(setting(row["metrics"]?.array ?? [], metricId: metricId, splitId: splitId, value: number))
        sets[index] = .object(row)
        return with(value, "sets", .array(sets))
    }

    public static func withFlatValue(_ value: JSONValue?, metricId: String, splitId: String?, to number: Double?) -> JSONValue? {
        with(value, "metrics", .array(setting(value?["metrics"]?.array ?? [], metricId: metricId, splitId: splitId, value: number)))
    }

    /// withAddedSet: a new set repeating the last one's values.
    public static func withAddedSet(_ value: JSONValue?) -> JSONValue? {
        var sets = value?["sets"]?.array ?? []
        guard sets.count < maxSets else { return value }
        sets.append(["metrics": sets.last?["metrics"] ?? [], "notes": .null])
        return with(value, "sets", .array(sets))
    }

    public static func withRemovedSet(_ value: JSONValue?, at index: Int) -> JSONValue? {
        with(value, "sets", .array((value?["sets"]?.array ?? []).enumerated().filter { $0.offset != index }.map(\.element)))
    }

    /// getPlannedValue: the plan's value for a metric (in a planned set, or among the flat values).
    public static func planned(_ value: JSONValue?, metricId: String, setIndex: Int? = nil, splitId: String? = nil) -> Double? {
        guard let value else { return nil }
        if let setIndex {
            guard let sets = value["sets"]?.array, sets.indices.contains(setIndex) else { return nil }
            return entry(sets[setIndex]["metrics"]?.array ?? [], metricId: metricId, splitId: splitId)
        }
        return entry(value["metrics"]?.array ?? [], metricId: metricId, splitId: splitId)
    }

    public enum PlanState: Sendable { case pending, met, under }

    /// evaluatePlannedMetric: lower meets the plan only when higher isn't better.
    public static func evaluate(planned: Double, actual: JSONValue?, higherIsBetter: Bool?) -> PlanState {
        guard let actual = actual?.number ?? actual?.string.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }) else { return .pending }
        return (higherIsBetter == false ? actual <= planned : actual >= planned) ? .met : .under
    }

    /// formatPlannedValue: the metric's precision without padding zeros.
    public static func format(_ value: Double, precision: Int) -> String {
        let rounded = (value * pow(10, Double(precision))).rounded() / pow(10, Double(precision))
        return rounded.rounded() == rounded ? String(Int(rounded)) : String(rounded)
    }

    /// summarizePrescription: "3 sets · 30m", "2 values · notes".
    public static func summary(_ value: JSONValue?) -> String {
        guard let value else { return "" }
        var parts: [String] = []
        if let rounds = value["rounds"]?.array, !rounds.isEmpty { parts.append("\(rounds.count) round\(rounds.count == 1 ? "" : "s")") }
        else if let sets = value["sets"]?.array, !sets.isEmpty { parts.append("\(sets.count) set\(sets.count == 1 ? "" : "s")") }
        else if let metrics = value["metrics"]?.array, !metrics.isEmpty { parts.append("\(metrics.count) value\(metrics.count == 1 ? "" : "s")") }
        let duration = durationText(value["duration_seconds"]?.number)
        if !duration.isEmpty { parts.append(duration) }
        let rows = (value["sets"]?.array ?? []) + (value["rounds"]?.array ?? [])
        if value["notes"].present != nil || rows.contains(where: { $0["notes"]?.string != nil }) { parts.append("notes") }
        let tagged = rows.flatMap { [$0] + ($0["slots"]?.array ?? []) }
        if ([value] + tagged).contains(where: { !($0["tags"]?.array ?? []).isEmpty }) { parts.append("tags") }
        return parts.joined(separator: " · ")
    }
}

/// client/src/utils/sessionPlanDraft.js: a dated plan's sections are the template's; only items change.
public enum PlanDraft {
    static func mapItems(_ sections: [JSONValue], _ index: Int, _ change: ([JSONValue]) -> [JSONValue]) -> [JSONValue] {
        sections.enumerated().map { offset, section in
            guard offset == index else { return section }
            var row = section.object ?? [:]
            row["items"] = .array(change(section["items"]?.array ?? []))
            return .object(row)
        }
    }

    /// addPlanItem: an activity (or circuit) added in the plan stays when template changes are pulled.
    public static func add(_ sections: [JSONValue], section: Int, activity: JSONValue, key: String = UUID().uuidString.lowercased()) -> [JSONValue] {
        let item: JSONValue = activity["circuit_definition_id"].present != nil
            ? ["type": "circuit", "circuit_definition_id": activity["circuit_definition_id"] ?? .null, "name": activity["name"] ?? "",
               "item_key": .string(key), "added_in_plan": true]
            : ["type": "activity", "activity_definition_id": activity["id"] ?? .null, "name": activity["name"] ?? "",
               "item_key": .string(key), "added_in_plan": true]
        return mapItems(sections, section) { $0 + [item] }
    }

    public static func remove(_ sections: [JSONValue], section: Int, item: Int) -> [JSONValue] {
        mapItems(sections, section) { items in items.enumerated().filter { $0.offset != item }.map(\.element) }
    }

    public static func move(_ sections: [JSONValue], section: Int, item: Int, by direction: Int) -> [JSONValue] {
        mapItems(sections, section) { items in
            let target = item + direction
            guard items.indices.contains(item), items.indices.contains(target) else { return items }
            var next = items
            next.swapAt(item, target)
            return next
        }
    }

    public static func setPrescription(_ sections: [JSONValue], section: Int, item: Int, to prescription: JSONValue?) -> [JSONValue] {
        mapItems(sections, section) { items in
            items.enumerated().map { offset, row in
                guard offset == item else { return row }
                var object = row.object ?? [:]
                if let prescription { object["prescription"] = prescription } else { object.removeValue(forKey: "prescription") }
                return .object(object)
            }
        }
    }
}

@MainActor
extension ProgramCalendarModel {
    /// GET …/days/{day}/plans?date: the day's templates' plans for that date.
    public func makeDayPlans(programId: String, dayId: String, date: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/programs/\(programId)/days/\(dayId)/plans",
                   query: ["date": date, "timezone": timeZone.identifier])
    }

    func planPath(_ programId: String, _ dayId: String, _ templateId: String, _ date: String) -> String {
        "\(rootId)/programs/\(programId)/days/\(dayId)/plans/\(templateId)/\(date)"
    }

    public func savePlan(programId: String, dayId: String, templateId: String, date: String, sections: [JSONValue], rowVersion: JSONValue?) async throws {
        var body: [String: JSONValue] = ["sections": .array(sections)]
        if let rowVersion, !rowVersion.isNull { body["row_version"] = rowVersion }
        _ = try await OnlineAction.send(app, "PUT", planPath(programId, dayId, templateId, date), body: .object(body),
                                        query: ["timezone": timeZone.identifier])
    }

    public func resetPlan(programId: String, dayId: String, templateId: String, date: String) async throws {
        _ = try await OnlineAction.send(app, "DELETE", planPath(programId, dayId, templateId, date), query: ["timezone": timeZone.identifier])
    }

    /// Loads an optional template into this date.
    public func loadPlan(programId: String, dayId: String, templateId: String, date: String) async throws {
        _ = try await OnlineAction.send(app, "POST", planPath(programId, dayId, templateId, date) + "/load", query: ["timezone": timeZone.identifier])
    }

    public func pullTemplate(programId: String, dayId: String, templateId: String, date: String, rowVersion: JSONValue?) async throws {
        var body: [String: JSONValue] = [:]
        if let rowVersion, !rowVersion.isNull { body["row_version"] = rowVersion }
        _ = try await OnlineAction.send(app, "POST", planPath(programId, dayId, templateId, date) + "/pull-template", body: .object(body),
                                        query: ["timezone": timeZone.identifier])
    }
}
