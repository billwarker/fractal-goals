import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// One session (pages/SessionDetail.jsx at phone width), from the phone's copy: its sections and their
/// activities and circuits, and every change queued as the web's offline session writes are, so a
/// session runs the same offline.
@MainActor
@Observable
public final class SessionDetailModel {
    public enum Pane: String, CaseIterable, Sendable { case details = "Details", progress = "Progress" }

    public enum Item: Identifiable {
        case activity(JSONValue)
        case circuit(JSONValue)

        public var id: String {
            switch self {
            case .activity(let instance): "activity:\(instance["id"]?.string ?? "")"
            case .circuit(let run): "circuit:\(run["id"]?.string ?? "")"
            }
        }
    }

    public struct Section: Identifiable {
        public let index: Int
        public let name: String
        public let items: [Item]
        public let raw: JSONValue
        public var id: Int { index }
    }

    public let rootId: String
    public let sessionId: String
    public private(set) var session: JSONValue?
    public private(set) var loaded = false
    public private(set) var definitions: [String: JSONValue] = [:]
    public private(set) var groups: [JSONValue] = []
    public private(set) var goals: [String: JSONValue] = [:]
    public private(set) var notes: [JSONValue] = []
    /// The selected circuit run, round, or member in Session Detail (matching web's selectedCircuitItem).
    public enum CircuitSelection: Equatable, Sendable {
        case run(runId: String)
        case round(runId: String, roundId: String)
        case member(runId: String, memberId: String, instanceId: String?, setIndex: Int?)
    }

    /// The activity (and set) the Progress pane follows.
    public var selectedInstanceId: String?
    /// The highlighted circuit run, round, or member (mutually exclusive with standalone activity selection).
    public var selectedCircuitItem: CircuitSelection?
    /// GET /sessions/{id}: what the synced record leaves out (the template's and activities' averages,
    /// each activity's comparison with its past), kept by this phone.
    public private(set) var served: JSONValue?
    /// GET …/activity-instantiation-summary: every activity's average, for a session just started on this phone or an
    /// activity just added, which `served` doesn't have yet. The Activities page keeps the same read.
    private var activitySummary: JSONValue?
    /// GET …/goals-view: the goals each activity counts toward.
    public private(set) var goalsView: JSONValue?
    public private(set) var goalsViewStale = false
    /// GET …/carried-notes: notes pinned to next time from earlier sessions.
    public private(set) var carriedNotes: JSONValue?
    /// GET …/previous-session-notes: session-level notes from earlier sessions in this fractal.
    public private(set) var previousSessionNotes: [JSONValue] = []
    /// GET …/activity-instances/{id}/progress: live comparison for in-progress instances without a saved comparison.
    public private(set) var liveProgress: [String: JSONValue] = [:]
    private var loadingProgress: Set<String> = []
    /// GET …/activities/{id}/history?limit=1: each activity's latest instance from another session
    /// (useActivityHistory), for Copy values from previous instance. A missing key: not asked yet.
    public private(set) var previousInstance: [String: JSONValue?] = [:]
    public private(set) var loadingPrevious: Set<String> = []
    public var selectedSetIndex: Int?
    public var pane: Pane?

    public func selectActivity(_ instanceId: String?, setIndex: Int? = nil) {
        selectedCircuitItem = nil
        selectedInstanceId = instanceId
        selectedSetIndex = setIndex
    }

    public func selectCircuitRun(_ runId: String) {
        selectedCircuitItem = .run(runId: runId)
        selectedInstanceId = nil
        selectedSetIndex = nil
    }

    public func selectCircuitRound(runId: String, roundId: String) {
        selectedCircuitItem = .round(runId: runId, roundId: roundId)
        selectedInstanceId = nil
        selectedSetIndex = nil
    }

    public func selectCircuitMember(runId: String, memberId: String, instanceId: String?, setIndex: Int?) {
        selectedCircuitItem = .member(runId: runId, memberId: memberId, instanceId: instanceId, setIndex: setIndex)
        selectedInstanceId = instanceId
        selectedSetIndex = setIndex
    }
    /// The goal the side pane scoped activities to (useSessionDetailUiState's goalScopeState), and its reads.
    public private(set) var scopedGoal: JSONValue?
    private var scopeCatalog: [JSONValue]?
    private var scopeInstanceLinked: [JSONValue] = []
    public private(set) var scopeFailed = false
    let app: AppModel

    public init(app: AppModel, rootId: String, sessionId: String, selectedInstanceId: String? = nil) {
        self.app = app
        self.rootId = rootId
        self.sessionId = sessionId
        self.selectedInstanceId = selectedInstanceId
    }

    public var levels: GoalLevels { app.goalLevels(rootId: rootId) }

    public var timeZone: TimeZone {
        app.timeZone
    }

    // MARK: Reading

    public func observe() async {
        async let session: Void = observeSession()
        async let definitions: Void = observe("activity") { self.definitions = Self.byId($0) }
        async let groups: Void = observe("activity_group") { self.groups = $0 }
        async let goals: Void = observe("goal") { self.goals = Self.byId($0) }
        async let notes: Void = observe(.init("note", rootId: rootId, sessionId: sessionId)) {
            self.notes = $0.filter { $0["deleted_at"].present == nil }
        }
        async let reads: Void = loadReads()
        _ = await (session, definitions, groups, goals, notes, reads)
    }

    public func loadReads() async {
        let served = CachedRead(app: app, path: "\(rootId)/sessions/\(sessionId)")
        let view = makeGoalsView()
        let carried = makeCarriedNotes()
        let prevNotes = makePreviousSessionNotes()
        async let a: Void = served.load()
        async let b: Void = view.load()
        async let c: Void = carried.load()
        async let d: Void = prevNotes.load()
        async let e: Void = loadActivitySummary()
        _ = await (a, b, c, d, e)
        carriedNotes = carried.value
        previousSessionNotes = Self.flattenPreviousSessionNotes(prevNotes.value)
        self.served = served.value
        if let value = view.value {
            goalsView = value
            goalsViewStale = view.stale
        }
    }

    /// The kept averages show at once, then the server's.
    private func loadActivitySummary() async {
        let read = CachedRead(app: app, path: "\(rootId)/sessions/activity-instantiation-summary")
        if activitySummary == nil { activitySummary = (try? app.account?.mirror.cached(read.key)) ?? nil }
        await read.load()
        activitySummary = read.value ?? activitySummary
    }

    /// Re-fetches GET /fractal/{root}/sessions/{id}/goals-view without clearing a valid view on transient error.
    public func reloadGoalsView() async {
        let view = makeGoalsView()
        await view.load()
        if let value = view.value {
            goalsView = value
            goalsViewStale = view.stale
        }
    }

    /// The session's manually scoped goal IDs, from goals-view or the local session record.
    public var manualGoalIds: [String] {
        goalsView?["manual_goal_ids"]?.array?.compactMap(\.string)
            ?? session?["attributes"]?["goal_ids"]?.array?.compactMap(\.string)
            ?? session?["goal_ids"]?.array?.compactMap(\.string)
            ?? []
    }

    /// The server's goals-view when available, or a local fallback built from synced goals/activities so a
    /// newly created or offline session still renders its goal hierarchy instead of an empty error message.
    public var effectiveGoalsView: JSONValue? {
        if let view = goalsView, view["goal_tree"].present != nil { return view }
        guard !goals.isEmpty else { return nil }
        let tree = GoalTree(rootId: rootId, goals: Array(goals.values), levels: levels)
        guard let rootNode = tree.nodes.first(where: { $0.id == rootId }) ?? tree.nodes.first else { return nil }
        var childrenByParent: [String: [GoalTree.Node]] = [:]
        for node in tree.nodes {
            if let parentId = node.parentId { childrenByParent[parentId, default: []].append(node) }
        }
        func buildJSON(_ node: GoalTree.Node) -> JSONValue {
            var obj = node.goal.object ?? [:]
            obj["children"] = .array((childrenByParent[node.id] ?? []).map(buildJSON))
            return .object(obj)
        }
        // The server's effective goals (GoalActivityLinks): linked directly or through a group (subgroups
        // included), every ancestor of those, and children inheriting from them.
        let links = GoalActivityLinks(goals: goals, activities: definitions, groups: groups)
        var byActivity: [String: JSONValue] = [:]
        var automatic = Set<String>()
        for inst in instances {
            if let defId = inst["activity_definition_id"]?.string, byActivity[defId] == nil {
                let ids = links.effectiveGoals(ofActivity: defId).sorted()
                byActivity[defId] = .array(ids.map(JSONValue.string))
                automatic.formUnion(ids)
            }
            automatic.formUnion(inst["associated_goal_ids"]?.array?.compactMap(\.string) ?? [])
        }
        let manual = manualGoalIds
        let all = Array(Set(manual).union(automatic))
        return .object([
            "goal_tree": buildJSON(rootNode),
            "manual_goal_ids": .array(manual.map(JSONValue.string)),
            "automatic_goal_ids": .array(automatic.sorted().map(JSONValue.string)),
            "session_goal_ids": .array(all.map(JSONValue.string)),
            "activity_goal_ids_by_activity": .object(byActivity),
        ])
    }

    /// PUT …/sessions/{id} with `goal_ids`: updates the session's manual goal scope and refreshes `goalsView`.
    public func updateSessionScope(goalIds: [String]) async throws {
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/sessions/\(sessionId)",
                                        body: ["goal_ids": .array(goalIds.map(JSONValue.string))])
        await reloadGoalsView()
    }

    /// POST …/goals: creates a sub-goal from the session hierarchy, adds it to the session's manual scope
    /// when no activity is selected (matching SessionGoalHierarchyPanel.jsx), and refreshes `goalsView`.
    public func createSubGoal(name: String, parentId: String) async throws {
        var body: [String: JSONValue] = ["name": .string(name), "parent_id": .string(parentId)]
        let selectedDefId = selectedInstanceId.flatMap(instance)?["activity_definition_id"]?.string
        if let selectedDefId { body["activity_definition_id"] = .string(selectedDefId) }
        let created = try await OnlineAction.send(app, "POST", "\(rootId)/goals", body: .object(body))
        let newGoalId = created?["id"]?.string ?? created?["attributes"]?["id"]?.string
        if let newGoalId, selectedDefId == nil {
            let existing = manualGoalIds
            if !existing.contains(newGoalId) {
                _ = try await OnlineAction.send(app, "PUT", "\(rootId)/sessions/\(sessionId)",
                                                body: ["goal_ids": .array((existing + [newGoalId]).map(JSONValue.string))])
            }
        }
        await reloadGoalsView()
    }

    var stats: JSONValue? {
        let own = session?["stats"]
        let hasOwn = !(own?["activity_durations"]?.object ?? [:]).isEmpty || own?["template"]?.object?.isEmpty == false
        return hasOwn ? own : served?["stats"] ?? own
    }

    /// The instance's comparison with its past: the synced record's, else the server's read, else live progress.
    public func progress(for instance: JSONValue) -> JSONValue? {
        if let own = instance["progress_comparison"].present { return own }
        guard let id = instance["id"]?.string else { return nil }
        if let fromServed = served?["activity_instances"]?.array?.first(where: { $0["id"]?.string == id })?["progress_comparison"].present {
            return fromServed
        }
        return liveProgress[id]
    }

    /// Fetches live progress comparison (GET /{rootId}/activity-instances/{instanceId}/progress) when an
    /// in-progress activity doesn't have a persisted comparison yet, matching useProgressComparison on web.
    public func loadProgress(for instanceId: String, force: Bool = false) async {
        guard !instanceId.isEmpty else { return }
        if !force && (liveProgress[instanceId] != nil || loadingProgress.contains(instanceId)) { return }
        loadingProgress.insert(instanceId)
        defer { loadingProgress.remove(instanceId) }
        let read = CachedRead(app: app, path: "\(rootId)/activity-instances/\(instanceId)/progress")
        await read.load()
        if let value = read.value {
            liveProgress[instanceId] = value
        }
    }

    /// Asks for the activity's latest instance in another session, once.
    public func loadPrevious(for definitionId: String) async {
        guard !definitionId.isEmpty, previousInstance[definitionId] == nil, !loadingPrevious.contains(definitionId) else { return }
        loadingPrevious.insert(definitionId)
        defer { loadingPrevious.remove(definitionId) }
        let read = CachedRead(app: app, path: "\(rootId)/activities/\(definitionId)/history",
                              query: ["limit": "1", "exclude_session": sessionId])
        await read.load()
        previousInstance[definitionId] = .some(read.value?.array?.first)
    }

    /// Copy values from previous instance: its sets (done as they were) and metrics, as copyActivityValuesFromSource.
    public func copyPreviousValues(into instance: JSONValue) async throws {
        guard let id = instance["id"]?.string, let definitionId = instance["activity_definition_id"]?.string,
              case let source?? = previousInstance[definitionId], source["id"]?.string != id else { return }
        let rows: [JSONValue] = (source["sets"]?.array ?? []).map { set in
            ["instance_id": .string(RecordOps.newId()), "completed": .bool(set["completed"]?.bool ?? false),
             "metrics": .array(Self.copiedMetrics(set["metrics"]?.array ?? []))]
        }
        if !rows.isEmpty || instance["sets"]?.array != nil { try await update(id, ["sets": .array(rows)]) }
        try await update(id, ["metrics": .array(Self.copiedMetrics(source["metrics"]?.array ?? source["metric_values"]?.array ?? []))])
    }

    /// cloneMetricRows: metric, split and value, leaving out the empty ones.
    nonisolated static func copiedMetrics(_ metrics: [JSONValue]) -> [JSONValue] {
        metrics.compactMap { metric in
            guard let metricId = metric["metric_id"].present ?? metric["metric_definition_id"].present,
                  let value = metric["value"].present, value != "" else { return nil }
            return ["metric_id": metricId, "split_id": metric["split_id"].present ?? metric["split_definition_id"].present ?? .null, "value": value]
        }
    }

    nonisolated static func byId(_ rows: [JSONValue]) -> [String: JSONValue] {
        Dictionary(rows.compactMap { row in row["id"]?.string.map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
    }

    private func observe(_ type: String, _ apply: @escaping @MainActor ([JSONValue]) -> Void) async {
        await observe(.init(type, rootId: rootId), apply)
    }

    private func observe(_ query: Mirror.Query, _ apply: @escaping @MainActor ([JSONValue]) -> Void) async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(query) { apply(entities.map(\.data)) }
        } catch {}
    }

    private func observeSession() async {
        async let own: Void = observeOwnSession()
        async let others: Void = observeOpenSessions()
        _ = await (own, others)
    }

    /// This session alone, not every session with its activities.
    private func observeOwnSession() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(.init("session", rootId: rootId, ids: [sessionId])) {
                session = entities.first?.data
                loaded = true
            }
        } catch {}
    }

    /// The fractal's open sessions, as summaries: whether another is running.
    private func observeOpenSessions() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await entities in mirror.observe(.init("session", rootId: rootId, open: true, summaries: true)) {
                anotherRunning = entities.contains { $0.id != sessionId && CreateSessionModel.isRunning($0.data) }
            }
        } catch {}
    }

    static func field(_ session: JSONValue?, _ key: String) -> JSONValue? {
        guard let session else { return nil }
        let value = session[key].nonNull ?? session["attributes"]?[key]
        return value?.isNull == true ? nil : value
    }

    public var name: String { session?["name"]?.string ?? "" }
    public var completed: Bool { Self.field(session, "completed")?.bool ?? false }
    /// Another session in the fractal still running: none can be duplicated meanwhile.
    public private(set) var anotherRunning = false
    /// useSessionDetailController's canDuplicateSession: completed, and no other session running.
    public var canDuplicate: Bool { completed && !anotherRunning }
    public var paused: Bool { Self.field(session, "is_paused")?.bool ?? false }
    public var isQuick: Bool { session.map(SessionOps.isQuick) ?? false }
    public var instances: [JSONValue] { session.map(SessionOps.instances) ?? [] }
    public var circuitRuns: [JSONValue] { session.map(SessionOps.circuitRuns) ?? [] }
    var sessionData: JSONValue { session?["attributes"]?["session_data"] ?? ["sections": []] }

    public func instance(_ id: String) -> JSONValue? { instances.first { $0["id"]?.string == id } }
    public func definition(for instance: JSONValue) -> JSONValue? { instance["activity_definition_id"]?.string.flatMap { definitions[$0] } }

    /// getSectionItems: a section's typed items, or its activity ids from before items existed.
    nonisolated static func items(_ section: JSONValue) -> [JSONValue] {
        if let items = section["items"]?.array { return items }
        return (section["activity_ids"]?.array ?? []).map { ["type": "activity", "activity_instance_id": $0] }
    }

    public var sections: [Section] {
        let byId = Self.byId(instances)
        let runs = Self.byId(circuitRuns)
        return (sessionData["sections"]?.array ?? []).enumerated().map { index, section in
            let items: [Item] = Self.items(section).compactMap { item in
                if item["type"]?.string == "circuit" {
                    return (item["circuit"].present ?? item["circuit_run_id"]?.string.flatMap { runs[$0] }).map(Item.circuit)
                }
                return item["activity_instance_id"]?.string.flatMap { byId[$0] }.map(Item.activity)
            }
            return Section(index: index, name: section["name"]?.string ?? "Section \(index + 1)", items: items, raw: section)
        }
    }

    /// The order every item has in the whole session, for "#1", "#2".
    public var positions: [String: Int] {
        var positions: [String: Int] = [:]
        for item in sections.flatMap(\.items) { positions[item.id] = positions.count + 1 }
        return positions
    }

    /// liveInstanceSeconds: a running timer's time so far, less its pauses and the session's current one.
    public func seconds(_ instance: JSONValue, at now: Date) -> Double {
        guard SessionOps.isRunning(instance), let start = instance["time_start"]?.string.flatMap(SessionCardContent.parseDate) else {
            return instance["duration_seconds"]?.number ?? 0
        }
        let pausedAt = paused ? Self.field(session, "last_paused_at")?.string.flatMap(SessionCardContent.parseDate) : nil
        let currentPause = pausedAt.map { $0 > start ? now.timeIntervalSince($0).rounded(.down) : 0 } ?? 0
        return max(0, now.timeIntervalSince(start).rounded(.down) - (instance["total_paused_seconds"]?.number ?? 0) - currentPause)
    }

    /// liveCircuitSeconds: a run's clock stops at its pause and at completion.
    public func seconds(run: JSONValue, at now: Date) -> Double {
        guard let start = run["time_start"]?.string.flatMap(SessionCardContent.parseDate), run["status"]?.string != "completed" else {
            return run["duration_seconds"]?.number ?? 0
        }
        let end = run["status"]?.string == "paused" ? run["last_paused_at"]?.string.flatMap(SessionCardContent.parseDate) ?? now : now
        return max(0, end.timeIntervalSince(start).rounded(.down) - (run["total_paused_seconds"]?.number ?? 0))
    }

    /// calculateSectionDurationFromInstanceIds without `live`: sums recorded durations only.
    public func recordedDuration(_ section: Section) -> Double {
        section.items.reduce(0) { total, item in
            switch item {
            case .activity(let instance): total + (instance["duration_seconds"]?.number ?? 0)
            case .circuit(let run): total + (run["duration_seconds"]?.number ?? 0)
            }
        }
    }

    /// calculateSectionDurationFromInstanceIds, with running timers counted live.
    public func duration(_ section: Section, at now: Date) -> Double {
        section.items.reduce(0) { total, item in
            switch item {
            case .activity(let instance): total + seconds(instance, at: now)
            case .circuit(let run): total + seconds(run: run, at: now)
            }
        }
    }

    /// The section's "Avg 33m" from the template's history.
    public func average(_ section: Section) -> String? {
        let stats = self.stats?["template"]?["section_stats"]
        let key = section.raw["template_section_id"]?.string ?? section.raw["id"]?.string
            ?? "legacy:\(section.index):\(section.name.trimmingCharacters(in: .whitespaces).lowercased())"
        return ActivityCardContent.average(stats?[key])
    }

    public func average(for instance: JSONValue) -> String? {
        instance["activity_definition_id"]?.string.flatMap { Self.average(activity: $0, stats: stats, summary: activitySummary) }
    }

    /// The session's own figure, else the fractal's: they are the same stored averages.
    nonisolated static func average(activity id: String, stats: JSONValue?, summary: JSONValue?) -> String? {
        let usage = summary?["summary_by_activity"]?[id]
        return ActivityCardContent.average(stats?["activity_durations"]?[id])
            ?? ActivityCardContent.average(["sample_count": usage?["duration_sample_count"] ?? .null,
                                            "average_duration_seconds": usage?["average_duration_seconds"] ?? .null])
    }

    public var anyRunning: Bool { instances.contains(where: SessionOps.isRunning) || circuitRuns.contains { $0["status"]?.string == "active" } }

    public func notes(for instanceId: String) -> [JSONValue] {
        notes.filter { $0["activity_instance_id"]?.string == instanceId }
            .sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
    }

    public var sessionNotes: [JSONValue] {
        notes.filter { $0["activity_instance_id"].present == nil && $0["context_type"]?.string == "session" }
            .sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
    }

    /// Target for CircuitRunNotes's quick-add composer (client/src/components/circuits/circuitNoteTarget.js).
    public struct CircuitNoteTarget: Equatable, Sendable {
        public let kind: String
        public let label: String
        public let placeholder: String
        public let fields: [String: JSONValue]
    }

    /// getCircuitNoteTarget: targets the selected member (set or activity), round, or the whole circuit run.
    public func circuitNoteTarget(for run: JSONValue) -> CircuitNoteTarget {
        let runId = run["id"]?.string ?? ""
        let runName = run["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "Activity circuit"
        let runSessionId = sessionId.isEmpty ? (run["session_id"]?.string ?? "") : sessionId
        let rounds = run["rounds"]?.array ?? []
        let slots = run["slots"]?.array ?? []

        if case .member(let selRunId, let selMemberId, _, _) = selectedCircuitItem, selRunId == runId {
            for round in rounds {
                let roundNumber = Int(round["round_number"]?.number ?? 0)
                if let member = (round["members"]?.array ?? []).first(where: { $0["id"]?.string == selMemberId }) {
                    let slot = slots.first { $0["id"] == member["circuit_run_slot_id"] }
                    if let instanceId = member["activity_instance_id"]?.string ?? slot?["activity_instance_id"]?.string {
                        let setId = member["activity_set_id"]?.string
                        let activityName = slot?["activity_name"]?.string ?? "Activity"
                        var fields: [String: JSONValue] = [
                            "context_type": "activity_instance",
                            "context_id": .string(instanceId),
                            "session_id": .string(runSessionId),
                            "activity_instance_id": .string(instanceId),
                            "activity_definition_id": slot?["activity_definition_id"] ?? .null,
                        ]
                        if let setId {
                            fields["activity_set_id"] = .string(setId)
                            if roundNumber > 0 { fields["set_index"] = .number(Double(roundNumber - 1)) }
                        }
                        return CircuitNoteTarget(
                            kind: setId != nil ? "set" : "activity",
                            label: activityName,
                            placeholder: setId != nil
                                ? "Note for \(activityName) · Set #\(roundNumber)..."
                                : "Note for \(activityName)...",
                            fields: fields
                        )
                    }
                }
            }
        }

        if case .round(let selRunId, let selRoundId) = selectedCircuitItem, selRunId == runId,
           let round = rounds.first(where: { $0["id"]?.string == selRoundId }) {
            let roundNumber = Int(round["round_number"]?.number ?? 0)
            return CircuitNoteTarget(
                kind: "round",
                label: "Round \(roundNumber)",
                placeholder: "Add a note about Round \(roundNumber)...",
                fields: [
                    "context_type": "circuit_round",
                    "context_id": .string(selRoundId),
                    "session_id": .string(runSessionId),
                ]
            )
        }

        return CircuitNoteTarget(
            kind: "circuit",
            label: runName,
            placeholder: "Add a note...",
            fields: [
                "context_type": "circuit_run",
                "context_id": .string(runId),
                "session_id": .string(runSessionId),
            ]
        )
    }

    /// getCircuitNotes: all notes belonging to this circuit run, its rounds, or its member activities/sets.
    public func circuitNotes(for run: JSONValue) -> [(note: JSONValue, annotation: String, typeLabel: String)] {
        let runId = run["id"]?.string ?? ""
        let runName = run["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "Activity circuit"
        let slotsById = Dictionary((run["slots"]?.array ?? []).compactMap { s in s["id"]?.string.map { ($0, s) } }, uniquingKeysWith: { a, _ in a })
        var roundAnnotations: [String: (String, String)] = [:]
        var setAnnotations: [String: (String, String)] = [:]
        var activityAnnotations: [String: (String, String)] = [:]

        for round in run["rounds"]?.array ?? [] {
            let roundNumber = Int(round["round_number"]?.number ?? 0)
            if let roundId = round["id"]?.string {
                roundAnnotations[roundId] = ("Round \(roundNumber)", "Circuit Round")
            }
            for (idx, member) in (round["members"]?.array ?? []).enumerated() {
                let slot = member["circuit_run_slot_id"]?.string.flatMap { slotsById[$0] }
                let instanceId = member["activity_instance_id"]?.string ?? slot?["activity_instance_id"]?.string
                let sortOrder = Int(member["sort_order"]?.number ?? Double(idx))
                let position = "\(roundNumber).\(sortOrder + 1)"
                let activityName = slot?["activity_name"]?.string ?? "Activity"
                if let setId = member["activity_set_id"]?.string {
                    setAnnotations[setId] = ("\(position) \(activityName) · Set \(roundNumber)", "Activity Set")
                } else if let instanceId {
                    activityAnnotations[instanceId] = ("\(position) \(activityName)", "Round Activity")
                }
            }
        }

        return notes
            .sorted { ($0["created_at"]?.string ?? "") > ($1["created_at"]?.string ?? "") }
            .compactMap { note in
                let contextType = note["context_type"]?.string
                let contextId = note["context_id"]?.string
                let match: (String, String)?
                if contextType == "circuit_run", contextId == runId {
                    match = (runName, "Activity Circuit")
                } else if contextType == "circuit_round", let contextId {
                    match = roundAnnotations[contextId]
                } else if contextType == "activity_instance" {
                    if let setId = note["activity_set_id"]?.string {
                        match = setAnnotations[setId]
                    } else if let instId = note["activity_instance_id"]?.string ?? contextId {
                        match = activityAnnotations[instId]
                    } else {
                        match = nil
                    }
                } else {
                    match = nil
                }
                guard let (annotation, typeLabel) = match else { return nil }
                return (note, annotation, typeLabel)
            }
    }

    /// Creates a note targeting a circuit run, round, or member (CircuitRunNotes handleAdd).
    public func addCircuitNote(_ content: String, target: CircuitNoteTarget, attachments: [JSONValue] = []) async throws {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        var fields = target.fields
        fields["content"] = .string(text)
        if !attachments.isEmpty {
            fields["attachments"] = .array(attachments.map { ["asset_id": $0["id"] ?? .null, "alt_text": ""] })
        }
        try await submit(SessionOps.noteCreate(rootId: rootId, sessionId: sessionId, fields: fields))
    }

    /// useInstanceLowestGoals: of the goals an activity counts toward (goals-view), those with no
    /// descendant also counting, plus any linked to this instance directly.
    public func lowestGoals(for instance: JSONValue) -> [JSONValue] {
        let definitionId = instance["activity_definition_id"]?.string ?? ""
        var ids = Set(goalsView?["activity_goal_ids_by_activity"]?[definitionId]?.array?.compactMap(\.string) ?? [])
        ids.formUnion(instance["associated_goal_ids"]?.array?.compactMap(\.string) ?? [])
        let parent = { (id: String) -> String? in
            let goal = self.goals[id]
            return (goal?["parent_id"].present ?? goal?["attributes"]?["parent_id"].present)?.string
        }
        let ancestors = Set(ids.flatMap { id -> [String] in
            var chain: [String] = []
            var cursor = parent(id)
            while let next = cursor, !chain.contains(next) { chain.append(next); cursor = parent(next) }
            return chain
        })
        return ids.subtracting(ancestors).compactMap { goals[$0] }.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }
    }

    // MARK: Writing

    /// Why a change wasn't made (a timer conflict, a missing record).
    public struct Failure: Error, LocalizedError, Sendable {
        public let message: String
        public let running: JSONValue?
        public var errorDescription: String? { message }
    }

    private func submit(_ draft: OpDraft?) async throws {
        guard let draft else { return }
        try await app.submit(draft)
    }

    private func current() throws -> JSONValue {
        guard let session else { throw Failure(message: "This session isn't on this phone yet.", running: nil) }
        return session
    }

    /// The unsent change this one would replace, so it begins from what that one began from.
    private func replaced(_ key: String) async -> JSONValue? {
        guard let log = app.account?.log else { return nil }
        return (try? await log.ops())?.last { $0.coalesceKey == key && $0.state == .pending }?.body
    }

    public nonisolated static func isRunning(_ instance: JSONValue) -> Bool { SessionOps.isRunning(instance) }

    public func start(_ instanceId: String, target: Double? = nil, switching: Bool = false) async throws {
        try await timer(instanceId, .start, target: target, switching: switching)
    }

    public func complete(_ instanceId: String) async throws { try await timer(instanceId, .complete) }
    public func resetTimer(_ instanceId: String) async throws { try await timer(instanceId, .reset) }

    func timer(_ instanceId: String, _ action: SessionOps.TimerAction, target: Double? = nil, switching: Bool = false) async throws {
        do {
            try await submit(SessionOps.timer(rootId: rootId, session: try current(), instanceId: instanceId, action: action,
                                              targetSeconds: target, switching: switching))
        } catch let conflict as SessionOps.TimerConflict {
            throw Failure(message: conflict.message, running: conflict.running.isNull ? nil : conflict.running)
        }
    }

    public func update(_ instanceId: String, _ updates: [String: JSONValue]) async throws {
        let key = SessionOps.instanceCoalesceKey(instanceId, updates)
        try await submit(SessionOps.updateInstance(rootId: rootId, session: try current(), instanceId: instanceId, updates: updates,
                                                   replaced: await replaced(key)))
    }

    public func sets(_ instance: JSONValue) -> [JSONValue] { instance["sets"]?.array ?? [] }

    public func addSet(_ instance: JSONValue) async throws {
        let set = MetricValues.emptySet(definition(for: instance), id: RecordOps.newId())
        try await update(instance["id"]?.string ?? "", ["sets": .array(sets(instance) + [set])])
    }

    public func removeSet(_ instance: JSONValue, at index: Int) async throws {
        var rows = sets(instance)
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
        try await update(instance["id"]?.string ?? "", ["sets": .array(rows)])
    }

    /// A set's metric, as typed. False when what was typed can't be read.
    @discardableResult
    public func setMetric(_ instance: JSONValue, set index: Int, metric: JSONValue, split: String?, typed: String) async throws -> Bool {
        guard let stored = MetricValues.storage(metric, typed), let metricId = metric["id"]?.string else { return false }
        var rows = sets(instance)
        guard rows.indices.contains(index) else { return false }
        let metrics = rows[index]["metrics"]?.array ?? []
        let value: JSONValue = .string(stored)
        guard MetricValues.value(metrics, metricId: metricId, splitId: split) != value else { return true }
        var row = rows[index].object ?? [:]
        row["metrics"] = .array(MetricValues.setting(metrics, metricId: metricId, splitId: split, to: value))
        rows[index] = .object(row)
        try await update(instance["id"]?.string ?? "", ["sets": .array(rows)])
        return true
    }

    /// handleCascade: a set's value into the following sets that have none.
    public func cascade(_ instance: JSONValue, from index: Int, metricId: String, split: String?, value: JSONValue) async throws {
        var rows = sets(instance)
        var changed = false
        for next in rows.indices where next > index {
            let metrics = rows[next]["metrics"]?.array ?? []
            guard MetricValues.isEmpty(MetricValues.value(metrics, metricId: metricId, splitId: split)) else { continue }
            var row = rows[next].object ?? [:]
            row["metrics"] = .array(MetricValues.setting(metrics, metricId: metricId, splitId: split, to: value))
            rows[next] = .object(row)
            changed = true
        }
        if changed { try await update(instance["id"]?.string ?? "", ["sets": .array(rows)]) }
    }

    /// A metric of an activity without sets.
    @discardableResult
    public func singleMetric(_ instance: JSONValue, metric: JSONValue, split: String?, typed: String) async throws -> Bool {
        guard let stored = MetricValues.storage(metric, typed), let metricId = metric["id"]?.string else { return false }
        let metrics = instance["metrics"]?.array ?? []
        guard MetricValues.value(metrics, metricId: metricId, splitId: split) != .string(stored) else { return true }
        try await update(instance["id"]?.string ?? "", ["metrics": .array(MetricValues.setting(metrics, metricId: metricId, splitId: split,
                                                                                              to: .string(stored)))])
        return true
    }

    public func setTime(_ instanceId: String, field: String, to date: Date?) async throws {
        try await update(instanceId, [field: date.map { .string(RecordOps.iso($0)) } ?? .null])
    }

    public func removeActivity(_ instanceId: String) async throws {
        try await submit(SessionOps.removeActivity(rootId: rootId, session: try current(), instanceId: instanceId))
        Task { await self.reloadGoalsView() }
    }

    public func addActivity(section: Int, definition: JSONValue, after: String? = nil) async throws -> String {
        let id = RecordOps.newId()
        let group = definition["group_id"]?.string.flatMap { id in groups.first { $0["id"]?.string == id } }?["name"]?.string
        try await submit(SessionOps.addActivity(rootId: rootId, session: try current(), sectionIndex: section, definition: definition,
                                                groupName: group, after: after, id: id))
        Task { await self.reloadGoalsView() }
        return id
    }

    /// Duplicate instance: a new one after it, with its sets (not done) and metrics.
    public func duplicate(_ instance: JSONValue, section: Int) async throws {
        guard let instanceId = instance["id"]?.string else { return }
        let definition = definition(for: instance) ?? ["id": instance["activity_definition_id"] ?? .null, "name": instance["name"] ?? "",
                                                       "has_sets": instance["has_sets"] ?? false, "has_metrics": instance["has_metrics"] ?? false]
        let id = try await addActivity(section: section, definition: definition, after: instanceId)
        let rows: [JSONValue] = sets(instance).map { set in
            ["instance_id": .string(RecordOps.newId()), "completed": false,
             "metrics": .array((set["metrics"]?.array ?? []).map { ["metric_id": $0["metric_id"] ?? $0["metric_definition_id"] ?? .null,
                                                                     "split_id": $0["split_id"] ?? .null, "value": $0["value"] ?? .null] })]
        }
        let metrics: [JSONValue] = (instance["metrics"]?.array ?? []).map {
            ["metric_id": $0["metric_id"] ?? $0["metric_definition_id"] ?? .null, "split_id": $0["split_id"] ?? .null, "value": $0["value"] ?? .null]
        }
        if !rows.isEmpty { try await update(id, ["sets": .array(rows)]) }
        if !metrics.isEmpty { try await update(id, ["metrics": .array(metrics)]) }
    }

    /// Clear logged values: its sets or metrics, and its times.
    public func clearValues(_ instance: JSONValue) async throws {
        guard let id = instance["id"]?.string else { return }
        let reset: [String: JSONValue] = ["completed": false, "time_start": .null, "time_stop": .null, "duration_seconds": .null,
                                          "target_duration_seconds": .null]
        if !sets(instance).isEmpty {
            try await update(id, reset.merging(["sets": []]) { $1 })
        } else {
            if !(instance["metrics"]?.array ?? []).isEmpty { try await update(id, ["metrics": []]) }
            try await update(id, reset)
        }
    }

    /// The plan without what the server adds when it reads it (withSectionItems).
    static func persisted(_ data: JSONValue, sections: [JSONValue]) -> JSONValue {
        var next = data.object ?? [:]
        next["sections"] = .array(sections.map { section in
            var row = section.object ?? [:]
            row["items"] = .array(items(section).map { item in
                item["type"]?.string == "circuit"
                    ? ["type": "circuit", "circuit_run_id": item["circuit_run_id"] ?? .null]
                    : ["type": "activity", "activity_instance_id": item["activity_instance_id"] ?? .null]
            })
            for key in ["activity_ids", "activities", "exercises"] { row.removeValue(forKey: key) }
            return .object(row)
        })
        return .object(next)
    }

    /// Moves an item up or down its section.
    public func reorder(section: Int, item index: Int, up: Bool) async throws {
        let target = up ? index - 1 : index + 1
        try await moveItem(section: section, from: index, to: target)
    }

    /// Moves an item from one index to another within its section (used by drag-to-reorder and the up/down rail).
    public func moveItem(section: Int, from index: Int, to target: Int) async throws {
        var sections = sessionData["sections"]?.array ?? []
        guard sections.indices.contains(section) else { return }
        var items = Self.items(sections[section])
        guard items.indices.contains(index), items.indices.contains(target), index != target else { return }
        let moved = items.remove(at: index)
        items.insert(moved, at: target)
        var row = sections[section].object ?? [:]
        row["items"] = .array(items)
        sections[section] = .object(row)
        try await submit(SessionOps.update(rootId: rootId, session: try current(),
                                           updates: ["session_data": Self.persisted(sessionData, sections: sections)]))
    }

    public func pause() async throws { try await submit(SessionOps.pause(rootId: rootId, session: try current())) }
    public func resume() async throws { try await submit(SessionOps.resume(rootId: rootId, session: try current())) }

    /// Complete or reopen the session (useSessionCompletion).
    public func setCompleted(_ completed: Bool) async throws {
        try await submit(SessionOps.update(rootId: rootId, session: try current(), updates: ["completed": .bool(completed)]))
    }

    public func updateSession(_ fields: [String: JSONValue]) async throws {
        try await submit(SessionOps.update(rootId: rootId, session: try current(), updates: fields))
    }

    // MARK: Notes

    /// A note on an activity (or one of its sets), or on the session.
    public func addNote(_ content: String, instance: JSONValue? = nil, setIndex: Int? = nil, attachments: [JSONValue] = []) async throws {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        var fields: [String: JSONValue] = ["content": .string(text), "session_id": .string(sessionId)]
        // useAttachmentDraft's payload: each uploaded asset by id; the placeholder shows the assets.
        if !attachments.isEmpty {
            fields["attachments"] = .array(attachments.map { ["asset_id": $0["id"] ?? .null, "alt_text": ""] })
        }
        if let instance, let instanceId = instance["id"]?.string {
            fields["context_type"] = "activity_instance"
            fields["context_id"] = .string(instanceId)
            fields["activity_instance_id"] = .string(instanceId)
            fields["activity_definition_id"] = instance["activity_definition_id"] ?? .null
            if let setIndex {
                fields["set_index"] = .number(Double(setIndex))
                if let setId = sets(instance)[safe: setIndex]?["id"]?.string { fields["activity_set_id"] = .string(setId) }
            }
        } else {
            fields["context_type"] = "session"
            fields["context_id"] = .string(sessionId)
        }
        try await submit(SessionOps.noteCreate(rootId: rootId, sessionId: sessionId, fields: fields))
    }

    public func updateNote(_ noteId: String, content: String) async throws {
        try await submit(SessionOps.noteUpdate(rootId: rootId, sessionId: sessionId, noteId: noteId, fields: ["content": .string(content)]))
    }

    public func updateNoteAttachments(_ noteId: String, attachments: [JSONValue]) async throws {
        let payload: [JSONValue] = attachments.map { item in
            .object(["asset_id": (item["asset_id"] ?? item["id"]) ?? .null, "alt_text": item["alt_text"] ?? ""])
        }
        try await submit(SessionOps.noteUpdate(rootId: rootId, sessionId: sessionId, noteId: noteId, fields: ["attachments": .array(payload)]))
    }

    public func deleteNote(_ noteId: String) async throws {
        try await submit(SessionOps.noteDelete(rootId: rootId, sessionId: sessionId, noteId: noteId))
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: The side pane's reads and actions

extension SessionDetailModel {
    public var templateName: String? {
        sessionData["template_name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            ?? served?["attributes"]?["session_data"]?["template_name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            ?? served?["template_name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    }
    public var templateColor: String {
        let own = SessionCardContent.templateColor(session ?? [:])
        if own != SessionTime.defaultTemplateColor { return own }
        return served.map(SessionCardContent.templateColor) ?? own
    }

    public var sessionStart: Date? { session.flatMap { Self.field($0, "session_start")?.string }.flatMap(SessionCardContent.parseDate) }

    /// The session's time so far (useSessionDuration): its recorded total once done, else since it
    /// started, less its pauses.
    public func sessionSeconds(at now: Date) -> Double? {
        guard let session else { return nil }
        if completed, let total = Self.field(session, "total_duration_seconds")?.number { return total }
        guard let start = sessionStart else { return nil }
        let end = Self.field(session, "session_end")?.string.flatMap(SessionCardContent.parseDate) ?? now
        let pausedAt = paused ? Self.field(session, "last_paused_at")?.string.flatMap(SessionCardContent.parseDate) : nil
        let current = pausedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return max(0, end.timeIntervalSince(start) - (Self.field(session, "total_paused_seconds")?.number ?? 0) - current)
    }

    /// The activities' time together (calculateSessionItemDuration).
    public func activitySeconds(at now: Date) -> Double { sections.reduce(0) { $0 + duration($1, at: now) } }

    public var pausedAt: Date? { paused ? Self.field(session, "last_paused_at")?.string.flatMap(SessionCardContent.parseDate) : nil }

    /// GET /fractal/{root}/sessions/{id}/goals-view: the goals this session's activities count toward.
    public func makeGoalsView() -> CachedRead { CachedRead(app: app, path: "fractal/\(rootId)/sessions/\(sessionId)/goals-view") }

    /// GET /activities/{id}/progress-timeline for the chosen instance: its past sessions to compare with.
    public func makeProgressTimeline(_ instance: JSONValue, limit: Int = 20) -> CachedRead? {
        guard let definitionId = instance["activity_definition_id"]?.string, let instanceId = instance["id"]?.string else { return nil }
        return CachedRead(app: app, path: "\(rootId)/activities/\(definitionId)/progress-timeline",
                          query: ["instance_id": instanceId, "limit": String(limit)])
    }

    public func setComparison(_ instance: JSONValue, mode: String, tagIds: [String]? = nil, sameTemplate: Bool, sameProgramDay: Bool) async throws {
        guard let instanceId = instance["id"]?.string else { return }
        let tags: [JSONValue] = if let tagIds {
            tagIds.map { ["id": .string($0)] }
        } else {
            instance["comparison_context"]?["tags"]?.array ?? []
        }
        try await app.submit(SessionOps.progressComparison(rootId: rootId, session: try currentSession(), instanceId: instanceId, mode: mode,
                                                           tags: tags, sameTemplate: sameTemplate, sameProgramDay: sameDayBool(sameProgramDay)))
    }

    private func sameDayBool(_ value: Bool) -> Bool { value }

    private func currentSession() throws -> JSONValue {
        guard let session else { throw Failure(message: "This session isn't on this phone yet.", running: nil) }
        return session
    }

    /// Deletes the session (a direct request on the web too, so it needs a connection).
    public func deleteSession() async throws {
        try await OnlineAction.send(app, "DELETE", "\(rootId)/sessions/\(sessionId)")
    }

    /// The instances in plan order, for the Progress pane's activity picker.
    public var orderedInstances: [JSONValue] {
        sections.flatMap(\.items).compactMap { if case .activity(let instance) = $0 { instance } else { nil } }
    }
}

// MARK: Tags (ActivityTagEditor) and goal links (InstanceGoalLinkControl)

extension SessionDetailModel {
    /// GET /activity-tags: the fractal's tag families and tags, in picker order, kept by this phone.
    public func makeTagCatalog() -> CachedRead { CachedRead(app: app, path: "\(rootId)/activity-tags", query: ["include_archived": "true"]) }

    /// toggleTagSelection: a tag in a single-select family replaces the family's other tag.
    nonisolated public static func toggle(_ selected: [String], tag: JSONValue, families: [JSONValue], catalog: [JSONValue]) -> [String] {
        guard let id = tag["id"]?.string else { return selected }
        if selected.contains(id) { return selected.filter { $0 != id } }
        if let familyId = tag["family_id"]?.string,
           families.first(where: { $0["id"]?.string == familyId })?["single_select"]?.bool == true {
            let members = Set(catalog.filter { $0["family_id"]?.string == familyId }.compactMap { $0["id"]?.string })
            return selected.filter { !members.contains($0) } + [id]
        }
        return selected + [id]
    }

    /// Replaces an instance's (or one set's) tags, queued with the session's changes.
    public func setTags(_ instance: JSONValue, setId: String? = nil, tags: [JSONValue]) async throws {
        guard let instanceId = instance["id"]?.string, let session else { return }
        try await app.submit(SessionOps.tags(rootId: rootId, session: session, instanceId: instanceId, setId: setId, tags: tags))
    }

    /// Creates a catalog tag (a direct request on the web too), restoring an archived one of that name.
    public func createTag(_ name: String, existing: JSONValue?) async throws -> JSONValue? {
        if let existing, existing["archived"]?.bool == true, let id = existing["id"]?.string {
            let restored = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/\(id)/restore",
                                                       body: ["version": existing["version"] ?? .null])
            return restored ?? existing
        }
        if let existing { return existing }
        return try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags", body: ["name": .string(TagNames.canonical(name))])
    }

    /// The tag picker's Edit: a catalog tag renamed or recoloured.
    public func updateTag(_ tag: JSONValue, name: String, color: String) async throws {
        guard let id = tag["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/activity-tags/\(id)",
                                        body: ["version": tag["version"] ?? .null, "name": .string(TagNames.canonical(name)),
                                               "color": .string(color)])
    }

    /// The tag picker's Archive: kept on what has it, no longer offered.
    public func archiveTag(_ tag: JSONValue) async throws {
        guard let id = tag["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/\(id)/archive", body: ["version": tag["version"] ?? .null])
    }

    /// How many items a tag is on, before deleting it (GET /activity-tags/{id}/impact's usage.total).
    public func tagUsage(_ tag: JSONValue) async throws -> Int {
        guard let id = tag["id"]?.string else { return 0 }
        let read = CachedRead(app: app, path: "\(rootId)/activity-tags/\(id)/impact")
        await read.load()
        guard let impact = read.value, !read.stale else {
            throw OnlineAction.Failure(message: read.failure ?? "Couldn't check where the tag is used.", offline: read.failure == nil)
        }
        return Int(impact["usage"]?["total"]?.number ?? 0)
    }

    /// The tag picker's Delete: gone from the catalog and everything it was on.
    public func deleteTag(_ tag: JSONValue, confirmation: String) async throws {
        guard let id = tag["id"]?.string else { return }
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/activity-tags/\(id)/hard-delete",
                                        body: ["version": tag["version"] ?? .null, "confirmation_name": .string(confirmation)])
    }

    /// Links or unlinks a goal for this instance, queued (a link and an unlink offline cancel out).
    // MARK: Goal scope (useSessionDetailController's activityGoalScope)

    /// What a scoped goal offers: its catalog (definition, group and inherited links) plus definitions whose
    /// instances were linked one-off to it or a goal under it; `instanceLinkedIds` are those only one-off links
    /// give (buildGoalScopeActivityIds).
    public struct GoalScope: Sendable {
        public let goal: JSONValue
        public let activityIds: Set<String>
        public let instanceLinkedIds: Set<String>
        public let loading: Bool
        public let failed: Bool
    }

    public var goalScope: GoalScope? {
        guard let goal = scopedGoal, let goalId = goal["id"]?.string else { return nil }
        let catalog = Set((scopeCatalog ?? []).compactMap { $0["id"]?.string })
        var linked = Set(scopeInstanceLinked.compactMap { $0["id"]?.string })
        let scopeIds = Self.scopeGoalIds(goalsView?["goal_tree"], goalId: goalId)
        for instance in instances where (instance["associated_goal_ids"]?.array ?? []).contains(where: { scopeIds.contains($0.string ?? "") }) {
            if let definition = instance["activity_definition_id"]?.string { linked.insert(definition) }
        }
        let instanceLinked = linked.subtracting(catalog)
        return GoalScope(goal: goal, activityIds: catalog.union(instanceLinked), instanceLinkedIds: instanceLinked,
                         loading: scopeCatalog == nil && !scopeFailed, failed: scopeFailed)
    }

    /// Scopes activities to the goal, or clears the scope when it's the scoped one (handleToggleGoalScope).
    public func toggleGoalScope(_ goal: JSONValue) async {
        guard let goalId = goal["id"]?.string else { return }
        if scopedGoal?["id"]?.string == goalId {
            clearGoalScope()
            return
        }
        scopedGoal = goal
        scopeCatalog = nil
        scopeInstanceLinked = []
        scopeFailed = false
        let catalog = CachedRead(app: app, path: "\(rootId)/goals/\(goalId)/activities")
        let linked = CachedRead(app: app, path: "\(rootId)/goals/\(goalId)/instance-linked-activities")
        async let a: Void = catalog.load()
        async let b: Void = linked.load()
        _ = await (a, b)
        guard scopedGoal?["id"]?.string == goalId else { return }
        scopeCatalog = catalog.value?.array ?? catalog.value?["activities"]?.array
        scopeFailed = scopeCatalog == nil
        // One-off links only widen the picker: without them, the catalog alone.
        scopeInstanceLinked = linked.value?.array ?? linked.value?["activities"]?.array ?? []
    }

    public func clearGoalScope() {
        scopedGoal = nil
        scopeCatalog = nil
        scopeInstanceLinked = []
        scopeFailed = false
    }

    /// collectGoalScopeIds: the goal and every goal under it in the session's tree (just the goal when absent).
    nonisolated static func scopeGoalIds(_ tree: JSONValue?, goalId: String) -> Set<String> {
        func find(_ node: JSONValue?) -> JSONValue? {
            guard let node else { return nil }
            if node["id"]?.string == goalId { return node }
            for child in node["children"]?.array ?? [] { if let found = find(child) { return found } }
            return nil
        }
        var ids: Set<String> = [goalId]
        var stack = [find(tree)].compactMap { $0 }
        while let node = stack.popLast() {
            if let id = node["id"]?.string { ids.insert(id) }
            stack.append(contentsOf: node["children"]?.array ?? [])
        }
        return ids
    }

    public func setGoalLink(_ instance: JSONValue, goalId: String, linked: Bool) async throws {
        guard let instanceId = instance["id"]?.string, let session else { return }
        try await app.submit(SessionOps.goalLink(rootId: rootId, session: session, instanceId: instanceId, goalId: goalId, remove: !linked))
    }
}

// MARK: Circuits (CircuitRunCard)

extension SessionDetailModel {
    public enum CircuitAction: Sendable { case start, complete, reset }

    public func circuit(_ runId: String, _ action: CircuitAction) async throws {
        guard let session else { return }
        do {
            let kind: CircuitOps.Action = switch action { case .start: .start; case .complete: .complete; case .reset: .reset }
            if let draft = try CircuitOps.timer(rootId: rootId, session: session, runId: runId, action: kind) { try await app.submit(draft) }
        } catch let conflict as CircuitOps.Conflict {
            throw Failure(message: conflict.message, running: nil)
        }
    }

    public func deleteCircuit(_ runId: String) async throws {
        guard let session else { return }
        try await app.submit(CircuitOps.delete(rootId: rootId, session: session, runId: runId))
    }

    public func addRound(_ runId: String) async throws {
        guard let session, let draft = CircuitOps.addRound(rootId: rootId, session: session, runId: runId) else { return }
        try await app.submit(draft)
    }

    public func removeRound(_ runId: String, roundId: String) async throws {
        guard let session, let draft = CircuitOps.removeRound(rootId: rootId, session: session, runId: runId, roundId: roundId) else { return }
        try await app.submit(draft)
    }

    /// The metrics a circuit slot's members record: the run's saved schema, else the activity's.
    public func slotMetrics(_ slot: JSONValue?) -> [JSONValue] {
        slot?["activity_schema"]?["metric_definitions"]?.array
            ?? slot?["activity_definition_id"]?.string.flatMap { definitions[$0] }?["metric_definitions"]?.array ?? []
    }

    /// One member's metric, as typed (stored as a number, as CircuitMemberMetrics does).
    @discardableResult
    public func setMemberMetric(_ runId: String, member: JSONValue, metric: JSONValue, split: String?, typed: String) async throws -> Bool {
        guard let session, let memberId = member["id"]?.string, let metricId = metric["id"]?.string,
              let stored = MetricValues.storage(metric, typed) else { return false }
        var rows: [JSONValue] = (member["metrics"]?.array ?? []).map { row in
            var value: [String: JSONValue] = ["metric_id": row["metric_id"] ?? row["metric_definition_id"] ?? .null, "value": row["value"] ?? .null]
            if let split = (row["split_id"].nonNull)?.string { value["split_id"] = .string(split) }
            return .object(value)
        }
        let matches = { (row: JSONValue) in row["metric_id"]?.string == metricId && row["split_id"]?.string == split }
        rows.removeAll(where: matches)
        if !stored.isEmpty, let number = Double(stored) {
            var row: [String: JSONValue] = ["metric_id": .string(metricId), "value": .number(number)]
            if let split { row["split_id"] = .string(split) }
            rows.append(.object(row))
        }
        guard let draft = CircuitOps.memberMetrics(rootId: rootId, session: session, runId: runId, memberId: memberId, metrics: rows) else { return false }
        try await app.submit(draft)
        return true
    }

    public func cascadeMember(_ runId: String, memberId: String, metricId: String, split: String?) async throws {
        guard let session, let draft = CircuitOps.cascade(rootId: rootId, session: session, runId: runId, memberId: memberId,
                                                         metricId: metricId, splitId: split) else { return }
        try await app.submit(draft)
    }
}

extension SessionDetailModel {
    /// GET /circuits: the fractal's circuit definitions (not synced), kept by this phone.
    public func makeCircuitDefinitions() -> CachedRead { CachedRead(app: app, path: "\(rootId)/circuits") }

    /// Adds a circuit to a section, queued with the ids the server derives.
    public func addCircuit(section: Int, definition: JSONValue) async throws {
        guard let session else { return }
        try await app.submit(CircuitOps.create(rootId: rootId, session: session, definition: definition, sectionIndex: section))
    }
}

extension SessionDetailModel {
    /// GET /activities/{id}/progress-series for the chosen instance: what the Progress chart plots.
    public func makeProgressSeries(_ instance: JSONValue) -> CachedRead? {
        guard let definitionId = instance["activity_definition_id"]?.string, let instanceId = instance["id"]?.string else { return nil }
        return CachedRead(app: app, path: "\(rootId)/activities/\(definitionId)/progress-series", query: ["instance_id": instanceId])
    }

    /// GET /{root}/goals/conditions?activity_id=: the goals on an activity, marked on its Progress chart.
    public func makeGoalConditions(activityId: String) -> CachedRead {
        CachedRead(app: app, path: "\(rootId)/goals/conditions", query: ["activity_id": activityId])
    }
}

extension SessionDetailModel {
    /// Save as Template (POST …/create-template), a direct request on the web too.
    public func saveAsTemplate(_ name: String, includePlan: Bool) async throws {
        try await sendUnsavedEdits()
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/sessions/\(sessionId)/create-template", body: [
            "name": .string(name.trimmingCharacters(in: .whitespaces)), "include_plan": .bool(includePlan),
        ])
    }

    /// The fractal's templates, to find the one this session was made from.
    public func makeTemplates() -> TemplatesModel { TemplatesModel(app: app, rootId: rootId) }

    /// Update the session's template (POST …/overwrite-from-session): this session's activities replace the template's.
    public func updateTemplate(_ template: JSONValue, includePlan: Bool) async throws {
        guard let id = template["id"]?.string else { return }
        try await sendUnsavedEdits()
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/session-templates/\(id)/overwrite-from-session", body: [
            "session_id": .string(sessionId), "include_plan": .bool(includePlan),
            "expected_revision": template["revision"] ?? 1,
        ])
    }

    /// The server builds the template from its copy of the session, so that copy must be current.
    private func sendUnsavedEdits() async throws {
        await app.syncNow()
        if try await app.account?.log.hasPending(scope: sessionId) == true {
            throw OnlineAction.Failure(message: "This session’s latest changes are still syncing. Try again in a moment.", offline: false)
        }
    }

    /// Duplicate (POST …/duplicate): only for a completed session while no other is in progress.
    public func duplicateSession() async throws -> String? {
        try await OnlineAction.send(app, "POST", "\(rootId)/sessions/\(sessionId)/duplicate", body: [:])?["id"]?.string
    }
}

// MARK: Carry-forward and attachments (useSessionNotes, carriedNotes.js, useAttachmentDraft)

extension SessionDetailModel {
    /// GET …/carried-notes: pins from earlier sessions waiting for this one, and those it used.
    public func makeCarriedNotes() -> CachedRead { CachedRead(app: app, path: "\(rootId)/sessions/\(sessionId)/carried-notes") }

    /// GET …/previous-session-notes: session-level notes from earlier sessions (SessionNotesPanel).
    public func makePreviousSessionNotes() -> CachedRead { CachedRead(app: app, path: "\(rootId)/sessions/\(sessionId)/previous-session-notes") }

    /// Flattens grouped previous-session notes into note rows tagged with `is_past`, `session_name`, `session_date`.
    nonisolated public static func flattenPreviousSessionNotes(_ value: JSONValue?) -> [JSONValue] {
        var result: [JSONValue] = []
        for group in value?.array ?? [] {
            let sessionName = group["session_name"].present
            let sessionDate = group["session_date"].present
            for note in group["notes"]?.array ?? [] {
                var obj = note.object ?? [:]
                obj["is_past"] = .bool(true)
                if let sessionName { obj["session_name"] = sessionName }
                if let sessionDate { obj["session_date"] = sessionDate }
                result.append(.object(obj))
            }
        }
        return result
    }

    /// POST …/activities/{id}/goals: updates the goals associated with an activity definition (ActivityAssociationModal).
    public func setActivityGoals(definitionId: String, goalIds: [String]) async throws {
        _ = try await OnlineAction.send(app, "POST", "\(rootId)/activities/\(definitionId)/goals",
                                        body: ["goal_ids": .array(goalIds.map(JSONValue.string))])
        await loadReads()
    }

    /// carriedNotesForInstance.
    nonisolated public static func carried(_ carried: JSONValue?, instance: JSONValue) -> [JSONValue] {
        let delivered = (carried?["delivered"]?.array ?? []).filter { $0["carried_into_instance_id"] == instance["id"] }
        let pending = (carried?["pending"]?.array ?? []).filter {
            $0["activity_definition_id"] == instance["activity_definition_id"] && $0["context_type"]?.string != "session"
        }
        return delivered + pending
    }

    /// carriedNotesForSession.
    nonisolated public static func carried(_ carried: JSONValue?, sessionId: String) -> [JSONValue] {
        (carried?["delivered"]?.array ?? []).filter { $0["carried_into_session_id"]?.string == sessionId }
            + (carried?["pending"]?.array ?? []).filter { $0["context_type"]?.string == "session" }
    }

    /// "Pinned to next Bench Press" while waiting, "Carried to next …" once used.
    nonisolated public static func carryLabel(_ note: JSONValue) -> String? {
        let target = note["context_type"]?.string == "session" ? "session" : note["activity_definition_name"]?.string ?? "activity"
        switch note["carry_forward"]?.string {
        case "pending": return "Pinned to next \(target)"
        case "delivered": return "Carried to next \(target)"
        default: return nil
        }
    }

    nonisolated public static func canCarry(_ note: JSONValue) -> Bool {
        note["carry_forward"]?.string != "delivered" && (note["activity_definition_id"].present != nil || note["context_type"]?.string == "session")
    }

    public func setCarryForward(_ noteId: String, on: Bool) async throws {
        try await app.submit(SessionOps.carryForward(rootId: rootId, sessionId: sessionId, noteId: noteId, on: on))
    }

    public func makeStorageConnections() -> CachedRead { Media.connections(app) }

    /// Uploads one file to the connected storage for a note's attachments.
    public func uploadAttachment(name: String, mimeType: String, data: Data, connections: JSONValue?,
                                 progress: (@MainActor (Double) -> Void)? = nil) async throws -> JSONValue {
        guard let provider = Media.destination(connections) else {
            throw Media.Failure(message: "Connect Google Drive or Dropbox in Settings to attach files.")
        }
        return try await Media.upload(app, rootId: rootId, provider: provider, name: name, mimeType: mimeType, data: data,
                                      maxBytes: connections?["limits"]?["max_file_bytes"]?.number, progress: progress)
    }

    public func mediaToken() async -> String? { await Media.mediaToken(app) }
    public func mediaURL(_ assetId: String, kind: String = "content", token: String?) -> URL? {
        Media.url(app, rootId: rootId, assetId: assetId, kind: kind, token: token)
    }
}

extension SessionDetailModel {
    /// Adds or removes a run- or round-scope tag (a catalog tag by id, or a new one by name).
    /// `replaces`: the single-select siblings it takes over from.
    public func setCircuitTag(_ runId: String, roundId: String? = nil, name: String, color: String?, definitionId: String?, assigned: Bool,
                              replaces: [String] = []) async throws {
        guard let session else { return }
        var data: [String: JSONValue] = ["name": .string(name), "color": color.map(JSONValue.string) ?? .null, "assigned": .bool(assigned)]
        if let definitionId { data["definition_id"] = .string(definitionId) }
        guard let draft = CircuitOps.tag(rootId: rootId, session: session, runId: runId, roundId: roundId, data: .object(data),
                                         replaces: replaces) else { return }
        try await app.submit(draft)
    }
}

extension SessionDetailModel {
    /// A quick session's activities in its saved order (QuickSessionWorkspace's buildOrderedInstances).
    public var quickInstances: [JSONValue] {
        let ids = sessionData["activity_ids"]?.array?.compactMap(\.string) ?? []
        guard !ids.isEmpty else { return instances }
        let byId = Self.byId(instances)
        return ids.compactMap { byId[$0] }
    }
}
