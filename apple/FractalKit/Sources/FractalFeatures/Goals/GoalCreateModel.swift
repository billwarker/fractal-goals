import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// Creating a goal under another, step by step (hooks/useGoalCreateFlow.js): which step is open, what is wrong
/// with the draft and where, and one safe submit. Everything chosen goes in one queued change, so a goal is never
/// half saved, and the draft keeps one id for its lifetime, so no number of taps or retries makes a second goal.
@MainActor
@Observable
public final class GoalCreateModel {
    public typealias Step = GoalCreateRules.Step

    /// "After creating this goal".
    public enum NextAction: String, Sendable { case done, sibling, child }

    /// Where the form should put the cursor; `key` changes each time, so the same field can be asked for twice.
    public struct FocusRequest: Equatable, Sendable {
        public let field: String
        public let key: Int
    }

    public struct Created: Equatable, Sendable {
        public let id: String
        public let type: String
        public let next: NextAction
        public let notice: String
    }

    public let parent: GoalDetailModel
    /// The activities and groups chosen so far, held here until the goal is saved.
    public let links: GoalActivitiesModel
    public private(set) var type: String
    public private(set) var step = Step.details
    public var values: GoalFormValues
    public var nextAction = NextAction.done
    public var pickerMinimized = false
    public var sequence: DraftSequence?
    /// What a change of level reset.
    public private(set) var levelNote: String?
    public private(set) var isCreating = false
    public private(set) var focusRequest: FocusRequest?

    private var start: GoalFormValues
    private var autoDeadline: String?
    /// Each error remembers the value it was about, so changing that value clears it.
    private var reported: [String: (message: String, value: String)] = [:]
    private var reportedCondition: (errors: [String: String], value: String) = ([:], "")
    private let draftId = RecordOps.newId()
    /// How long the form waits for the server before leaving the change to the queue.
    var patience: Duration = .seconds(8)

    public init(parent: GoalDetailModel, type: String) {
        self.parent = parent
        self.type = type
        links = GoalActivitiesModel(draftUnder: parent)
        var values = GoalFormValues()
        let due = parent.defaultDeadline(for: type)
        values.deadline = due ?? ""
        autoDeadline = due
        self.values = values
        start = values
    }

    // MARK: What the form shows

    public var level: JSONValue? { parent.levels.level(named: type) }
    public var descriptionRequired: Bool { level?["description_required"]?.bool ?? false }
    public var canHaveChildren: Bool { type != "ImmediateGoal" }

    public var capacityMessage: String? {
        GoalCreateRules.capacityMessage(
            parentName: parent.name,
            childCount: parent.goals.values.filter {
                GoalDetailModel.field($0, "parent_id")?.string == parent.goalId && GoalDetailModel.field($0, "deleted_at") == nil
            }.count,
            limit: parent.levelConfig?["max_children"]?.number.map { Int($0) })
    }

    /// The badge as the goal would have it, by the same rules as every saved goal.
    public var smart: [Bool] {
        let status = SmartGoals.status(GoalCreateRules.draftGoal(values, type: type, activityIds: links.directIds, level: level))
        return [status.specific, status.measurable, status.achievable, status.reviewed, status.timeBound]
    }

    /// What a threshold can count: the chosen activities, and those in the chosen groups.
    public var eligibleActivityIds: Set<String> {
        parent.expandedActivityIds(directIds: Set(links.directIds), linkedGroupIds: Set(links.groupIds))
    }

    public var hasLinks: Bool { !links.directIds.isEmpty || !links.groupIds.isEmpty }

    /// Whether a step holds something the user chose (its tick).
    public func hasContent(_ step: Step) -> Bool {
        switch step {
        case .details: !values.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .activities: hasLinks
        case .completion: values.completionCondition != "manual"
        case .sequence: (sequence?.stepIds.count ?? 0) >= 2
        }
    }

    // MARK: Errors

    private func current(_ field: String) -> String {
        switch field {
        case "name": values.name
        case "description": values.description
        case "deadline": values.deadline
        case "started_at": values.startedAt
        case "type", "level_id": type
        case "activity_ids": links.directIds.joined(separator: ",")
        case "group_ids": links.groupIds.joined(separator: ",")
        case "completion_condition": values.completionCondition
        case "condition": conditionValue
        case "sequence": "\(sequence?.trackId ?? "")|\((sequence?.stepIds ?? []).joined(separator: ","))"
        default: ""
        }
    }

    private var conditionValue: String { "\(values.completionCondition)|\(values.conditionDraft.map { "\($0)" } ?? "")" }

    public var errors: [String: String] {
        reported.filter { $0.value.value == current($0.key) }.mapValues(\.message)
    }

    /// The threshold editor's own errors, until the threshold changes.
    public var conditionErrors: [String: String] { reportedCondition.value == conditionValue ? reportedCondition.errors : [:] }

    public func hasError(_ step: Step) -> Bool { errors.keys.contains { GoalCreateRules.step(for: $0) == step } }

    /// The messages the open step shows above its fields: those that no field on it shows.
    public var bannerMessages: [String] {
        let inline: Set<String> = step == .details ? ["name", "description", "started_at", "deadline"] : []
        var messages = step == .details ? [capacityMessage].compactMap { $0 } : []
        for (field, message) in errors.sorted(by: { $0.key < $1.key })
        where !inline.contains(field) && (GoalCreateRules.step(for: field) ?? step) == step && !messages.contains(message) {
            messages.append(message)
        }
        return messages
    }

    /// Shows problems, opening the first step that has one and asking for its field.
    private func report(_ problems: [String: String]) {
        reported = Dictionary(uniqueKeysWithValues: problems.map { ($0.key, ($0.value, current($0.key))) })
        let order = { (field: String) in GoalCreateRules.step(for: field)?.rawValue ?? Int.max }
        // "name" before "description", as they stand on the page.
        guard let first = problems.keys.min(by: { (order($0), $0 == "name" ? 0 : 1, $0) < (order($1), $1 == "name" ? 0 : 1, $1) }) else { return }
        if let target = GoalCreateRules.step(for: first) { step = target }
        focusRequest = FocusRequest(field: first, key: (focusRequest?.key ?? 0) + 1)
    }

    // MARK: Moving about

    private var detailsErrors: [String: String] {
        GoalCreateRules.detailsErrors(name: values.name, description: values.description, descriptionRequired: descriptionRequired)
    }

    public func go(to next: Step) {
        guard !isCreating else { return }
        if next != .details {
            let problems = detailsErrors
            if !problems.isEmpty { return report(problems) }
        }
        step = next
    }

    /// A new level can rule out choices already made: those reset, and the form says so.
    public func changeLevel(to next: String) {
        guard next != type, !isCreating else { return }
        var notes: [String] = []
        if next == "ImmediateGoal" {
            if values.completionCondition == "children" {
                values.completionCondition = "manual"
                notes.append("Completion is manual again: \(typeDisplayName(next))s have no child goals.")
            }
            if nextAction == .child { nextAction = .done }
        }
        if (sequence?.stepIds.count ?? 0) >= 2 { notes.append("The sequence was cleared: it only orders goals at the same level.") }
        sequence = nil
        type = next
        levelNote = notes.isEmpty ? nil : notes.joined(separator: " ")
        // The level's usual deadline, unless the user has set or cleared one.
        guard values.deadline.isEmpty ? autoDeadline == nil : values.deadline == autoDeadline else { return }
        autoDeadline = parent.defaultDeadline(for: next)
        values.deadline = autoDeadline ?? ""
    }

    // MARK: Leaving

    public var isDirty: Bool {
        var untouched = start
        if values.deadline == autoDeadline ?? "" { untouched.deadline = values.deadline }
        return values != untouched || hasLinks || sequence != nil
    }

    public var discardMessage: String {
        "What you’ve entered will be lost." + (links.madeAnything ? " Activities and groups you made stay in your library." : "")
    }

    // MARK: The sequence

    public var siblings: [JSONValue] { parent.sequenceSiblings(for: type) }

    public var sequenceSteps: [GoalCreateRules.SequenceStep] {
        (sequence?.stepIds ?? [DraftSequence.newGoal]).map { id in
            .init(id: id, completed: parent.goals[id]?["completed"]?.bool ?? false)
        }
    }

    /// Siblings not in any sequence, nor in this draft.
    public var unsequencedSiblings: [JSONValue] {
        let steps = Set(sequenceSteps.map(\.id))
        return siblings.filter { GoalDetailModel.field($0, "sequence_track_id") == nil && !steps.contains($0["id"]?.string ?? "") }
    }

    /// The parent's other sequences at this level, each in step order. None once one is joined.
    public var joinableTracks: [(id: String, members: [JSONValue])] {
        guard sequence?.trackId == nil else { return [] }
        var order: [String] = []
        var members: [String: [JSONValue]] = [:]
        for sibling in siblings {
            guard let track = GoalDetailModel.field(sibling, "sequence_track_id")?.string else { continue }
            if members[track] == nil { order.append(track) }
            members[track, default: []].append(sibling)
        }
        let position = { (goal: JSONValue) in GoalDetailModel.field(goal, "sequence_position")?.number ?? 0 }
        return order.map { ($0, members[$0]!.sorted { position($0) < position($1) }) }
    }

    public func addToSequence(_ sibling: JSONValue) {
        guard let id = sibling["id"]?.string else { return }
        setSequence(GoalCreateRules.adding(.init(id: id, completed: sibling["completed"]?.bool ?? false), to: sequenceSteps))
    }

    public func join(track: String) {
        guard let members = joinableTracks.first(where: { $0.id == track })?.members else { return }
        sequence = DraftSequence(trackId: track, stepIds: members.compactMap { $0["id"]?.string } + [DraftSequence.newGoal])
    }

    public func leaveSequence() { sequence = nil }

    public func removeFromSequence(_ id: String) {
        guard id != DraftSequence.newGoal else { return }
        setSequence(sequenceSteps.map(\.id).filter { $0 != id })
    }

    public func moveInSequence(from: Int, to: Int) {
        var ids = sequenceSteps.map(\.id)
        guard ids.indices.contains(from), ids.indices.contains(to), from != to else { return }
        ids.insert(ids.remove(at: from), at: to)
        setSequence(ids)
    }

    private func setSequence(_ ids: [String]) {
        sequence = ids.count < 2 ? nil : DraftSequence(trackId: sequence?.trackId, stepIds: ids)
    }

    // MARK: Creating

    var fields: [String: JSONValue] {
        var fields = values.payload(usesReviews: false)
        fields["type"] = .string(type)
        fields["parent_id"] = .string(parent.goalId)
        if !links.directIds.isEmpty { fields["activity_ids"] = .array(links.directIds.map(JSONValue.string)) }
        if !links.groupIds.isEmpty { fields["group_ids"] = .array(links.groupIds.map(JSONValue.string)) }
        if let sequence, sequence.stepIds.count >= 2 {
            var body: [String: JSONValue] = [
                "goal_ids": .array(sequence.stepIds.map { .string($0 == DraftSequence.newGoal ? draftId : $0) }),
            ]
            if let track = sequence.trackId { body["track_id"] = .string(track) }
            fields["sequence"] = .object(body)
        }
        return fields
    }

    /// Creates the goal. Nil when something needs fixing first (the form shows what), or one is already on its way.
    public func submit() async -> Created? {
        guard !isCreating else { return nil }
        let conditionProblems = values.conditionErrors(activities: links.definitions)
        reportedCondition = (conditionProblems, conditionValue)
        var problems = detailsErrors
        if let capacityMessage { problems["parent_id"] = capacityMessage }
        if !conditionProblems.isEmpty { problems["condition"] = "Finish the completion threshold, or choose Manual." }
        reported = [:]
        guard problems.isEmpty else {
            report(problems)
            return nil
        }
        isCreating = true
        defer { isCreating = false }
        let name = values.name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await parent.app.createGoal(rootId: parent.rootId, id: draftId, fields: fields, patience: patience)
            switch result {
            case .saved: return Created(id: draftId, type: type, next: nextAction, notice: "Goal created: \(name)")
            case .waiting:
                return Created(id: draftId, type: type, next: nextAction, notice: "“\(name)” is saved here and will sync when you’re online")
            case .refused(let field, let message):
                // A refusal about a field the form doesn't show still needs saying.
                report([field.flatMap { GoalCreateRules.step(for: $0) == nil ? nil : $0 } ?? "general": message])
                return nil
            }
        } catch {
            report(["general": OnlineAction.message(error)])
            return nil
        }
    }
}

/// What became of a goal sent to be created.
public enum GoalCreateResult: Equatable, Sendable {
    case saved
    /// No answer yet: it is in the queue, shown here, and goes when it can.
    case waiting
    case refused(field: String?, message: String)
}

extension AppModel {
    /// Queues a new goal and waits a little for the server's answer, so a form can show a refusal while it's still
    /// open. A refused one is taken back out of the queue: the form holds it, to correct and send again.
    func createGoal(rootId: String, id: String, fields: [String: JSONValue], patience: Duration = .seconds(8)) async throws -> GoalCreateResult {
        let opId = try await submit(RecordOps.goalCreate(rootId: rootId, id: id, fields: fields))
        guard let log = account?.log else { return .waiting }
        let clock = ContinuousClock()
        let deadline = clock.now + patience
        while true {
            guard let op = try await log.ops().first(where: { $0.opId == opId }) else { break }
            if op.state == .acked { break }
            if op.state == .rejected {
                let error = op.lastError
                try await log.discard(opId)
                await refreshQueueCounts()
                return .refused(field: error?.field, message: error?.message ?? "The server refused this goal.")
            }
            // Tried without an answer, or no signal to try with: the queue has it from here.
            if op.lastError != nil || !isOnline || clock.now >= deadline {
                await refreshQueueCounts()
                return .waiting
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        await refreshQueueCounts()
        // The rest of what the server worked out (its level, its place in the sequence) follows on its own.
        Task { await syncNow() }
        return .saved
    }
}

extension GoalDetailModel {
    /// Creates a child goal from a small form of its own (a chart's "Create child goal"), throwing a refusal.
    public func createChild(type childType: String, values: GoalFormValues) async throws {
        var fields = values.payload(usesReviews: false)
        fields["type"] = .string(childType)
        fields["parent_id"] = .string(goalId)
        if case .refused(_, let message) = try await app.createGoal(rootId: rootId, id: RecordOps.newId(), fields: fields) {
            throw OnlineAction.Failure(message: message, offline: false)
        }
    }
}
