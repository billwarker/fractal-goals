import FractalAPI

/// client/src/utils/circuitSummaryTags.js: where a circuit's tags show on the sessions page. The server puts a
/// circuit's and a round's tags on their members too, so each tag shows once, at the level it was set.
public struct CircuitSummaryTags: Sendable {
    public struct Member: Sendable {
        /// The activity's own tags, once per activity instance.
        public var activity: [JSONValue] = []
        public var set: [JSONValue] = []
    }

    public struct Round: Sendable {
        public let tags: [JSONValue]
        public let members: [Member]
    }

    public let circuit: [JSONValue]
    public let rounds: [Round]

    public init(circuit: JSONValue, instances: [JSONValue]) {
        let byId = { (rows: [JSONValue]) in
            Dictionary(rows.compactMap { row in row["id"]?.string.map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
        }
        let slots = byId(circuit["slots"]?.array ?? [])
        let instancesById = byId(instances)
        let circuitTags = Self.scopeTags(circuit["tags"])
        var shownInstances = Set<String>()
        self.circuit = circuitTags
        rounds = (circuit["rounds"]?.array ?? []).map { round in
            let roundTags = Self.scopeTags(round["tags"])
            let members = (round["members"]?.array ?? []).map { member -> Member in
                let slot = member["circuit_run_slot_id"]?.string.flatMap { slots[$0] }
                guard let instanceId = member["activity_instance_id"]?.string ?? slot?["activity_instance_id"]?.string,
                      let instance = instancesById[instanceId] else { return Member() }
                let isFirst = shownInstances.insert(instanceId).inserted
                let instanceTags = instance["tags"]?.array ?? []
                let setId = member["activity_set_id"]?.string
                // A set-based activity spans every round, so one round's tags never cover it.
                let own = Self.without(instanceTags, setId == nil ? circuitTags + roundTags : circuitTags)
                let set = setId.flatMap { id in instance["sets"]?.array?.first { $0["id"]?.string == id } }
                return Member(activity: isFirst ? own : [],
                              set: Self.without(set?["tags"]?.array ?? [], instanceTags + circuitTags + roundTags))
            }
            return Round(tags: roundTags, members: members)
        }
    }

    /// Run and round tags, identified by their catalog tag as an activity's tags are.
    public static func scopeTags(_ tags: JSONValue?) -> [JSONValue] {
        (tags?.array ?? []).map { tag in
            guard var row = tag.object, let id = row["definition_id"]?.string else { return tag }
            row["id"] = .string(id)
            return .object(row)
        }
    }

    private static func without(_ tags: [JSONValue], _ shown: [JSONValue]) -> [JSONValue] {
        let ids = Set(shown.compactMap { $0["id"]?.string })
        return tags.filter { !ids.contains($0["id"]?.string ?? "") }
    }
}
