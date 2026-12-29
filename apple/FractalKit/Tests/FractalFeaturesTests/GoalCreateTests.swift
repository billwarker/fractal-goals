import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Synchronization
import Testing
@testable import FractalFeatures

@Suite("Creating a goal: the web's own cases")
struct GoalCreateSharedCaseTests {
    private func strings(_ value: JSONValue?) -> [String] { value?.array?.compactMap(\.string) ?? [] }

    @Test func theDraftsSmartBadge() {
        let cases = SharedModelCaseTests.load("goal_smart_draft_cases.json")["cases"]?.array ?? []
        #expect(cases.count == 10)
        for testCase in cases {
            let draft = testCase["draft"]!, expected = testCase["expected"]!
            var values = GoalFormValues()
            values.description = draft["description"]?.string ?? ""
            values.completionCondition = draft["completionCondition"]?.string ?? ""
            values.deadline = draft["deadline"]?.string ?? ""
            values.reviewsOn = draft["reviewsOn"]?.bool ?? true
            let status = SmartGoals.status(GoalCreateRules.draftGoal(values, type: "MidTermGoal", activityIds: strings(draft["activityIds"]),
                                                                     level: draft["level"]))
            let actual = [status.specific, status.measurable, status.achievable, status.reviewed, status.timeBound]
            #expect(actual == ["specific", "measurable", "achievable", "reviewed", "timeBound"].map { expected[$0]?.bool }, "\(testCase["name"]!)")
        }
    }

    @Test func addingSiblingsToTheSequence() {
        let step = { (row: JSONValue) in GoalCreateRules.SequenceStep(id: row["id"]?.string ?? "", completed: row["completed"]?.bool ?? false) }
        let cases = SharedModelCaseTests.load("goal_create_sequence_cases.json")["cases"]?.array ?? []
        #expect(cases.count == 6)
        for testCase in cases {
            let steps = (testCase["steps"]?.array ?? []).map(step), sibling = step(testCase["candidate"]!)
            let ids = GoalCreateRules.adding(sibling, to: steps)
            #expect(ids == strings(testCase["expected"]), "\(testCase["name"]!)")
            let after = ids.compactMap { id in (steps + [sibling]).first { $0.id == id } }
            #expect(after.map { GoalCreateRules.status(of: $0.id, in: after) } == strings(testCase["statuses"]), "\(testCase["name"]!)")
        }
    }

    @Test func theParentsActivities() {
        let ids = { (rows: JSONValue?) in Set((rows?.array ?? []).compactMap { $0["id"]?.string }) }
        let cases = SharedModelCaseTests.load("branch_activity_scope_cases.json")["cases"]?.array ?? []
        #expect(cases.count == 6)
        for testCase in cases {
            let scope = BranchActivityScope(
                parentId: testCase["parentGoalId"]?.string, rootId: testCase["rootId"]?.string ?? "", parent: nil,
                activities: testCase["activityDefinitions"]?.array ?? [], groups: testCase["activityGroups"]?.array ?? [],
                linkedActivityIds: ids(testCase["fetchedParentActivities"]), linkedGroupIds: ids(testCase["fetchedParentGroups"]))
            #expect(scope.activityIds.sorted() == strings(testCase["expected"]?["activityIds"]), "\(testCase["name"]!)")
            #expect(scope.groupIds.sorted() == strings(testCase["expected"]?["groupIds"]), "\(testCase["name"]!)")
        }
    }

    @Test func whatTheFormRefuses() {
        let rules = SharedModelCaseTests.load("goal_create_rule_cases.json")
        for row in rules["steps"]?.array ?? [] {
            #expect(GoalCreateRules.step(for: row["field"]?.string ?? "")?.rawValue == row["step"]?.number.map { Int($0) }, "\(row)")
        }
        for row in rules["details"]?.array ?? [] {
            let input = row["input"]!
            let errors = GoalCreateRules.detailsErrors(name: input["name"]?.string ?? "", description: input["description"]?.string ?? "",
                                                       descriptionRequired: input["descriptionRequired"]?.bool ?? false)
            #expect(errors == (row["expected"]?.object ?? [:]).compactMapValues(\.string), "\(row)")
        }
        for row in rules["capacity"]?.array ?? [] {
            let message = GoalCreateRules.capacityMessage(parentName: row["name"]?.string ?? "", childCount: Int(row["count"]?.number ?? 0),
                                                          limit: row["limit"]?.number.map { Int($0) })
            #expect(message == row["expected"]?.string, "\(row)")
        }
    }
}

/// Answers requests from a closure and remembers them, in place of the network.
private final class Server: HTTPTransport {
    struct Sent: Sendable { let method, path: String; let body: JSONValue? }
    typealias Answer = @Sendable (Sent) throws -> (Int, JSONValue)
    private let state: Mutex<(answer: Answer, sent: [Sent])>

    init(_ answer: @escaping Answer) { state = Mutex((answer, [])) }
    func answer(_ answer: @escaping Answer) { state.withLock { $0.answer = answer } }
    /// The changes sent, not the reads around them.
    var writes: [Sent] { state.withLock { $0.sent.filter { $0.method != "GET" } } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let sent = Sent(method: request.httpMethod ?? "GET", path: String(request.url!.path.dropFirst("/api/".count)),
                        body: try request.httpBody.map { try JSONDecoder().decode(JSONValue.self, from: $0) })
        let answer = state.withLock { state in
            state.sent.append(sent)
            return state.answer
        }
        let (status, body) = try answer(sent)
        return (try JSONEncoder().encode(body), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!)
    }
}

private struct NoSignal: Error {}

@MainActor
@Suite("Creating and deleting a goal on the phone")
struct GoalCreateModelTests {
    private static func goal(_ id: String, _ name: String, type: String, parent: String?, _ extra: [String: JSONValue] = [:]) -> Mirror.Change {
        var data: [String: JSONValue] = ["id": .string(id), "name": .string(name), "type": .string(type), "completed": false,
                                         "attributes": ["parent_id": parent.map(JSONValue.string) ?? .null, "root_id": "r"]]
        data.merge(extra) { _, new in new }
        return .init(type: "goal", id: id, rootId: "r", deleted: false, data: .object(data))
    }

    /// A signed-in app on a fake server, with a goal ("p") that has two children, one of them done.
    private func setUp(maxChildren: Int? = nil, _ answer: @escaping Server.Answer) throws -> (AppModel, Server, GoalDetailModel) {
        let server = Server(answer)
        let configuration = APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "Test")
        let account = try AccountSync(userId: "u", directory: nil, api: APIClient(configuration: configuration, transport: server))
        let changes = [
            Self.goal("r", "Play jazz", type: "UltimateGoal", parent: nil),
            Self.goal("p", "Harmony", type: "LongTermGoal", parent: "r"),
            Self.goal("a", "Done one", type: "MidTermGoal", parent: "p", ["completed": true, "sort_order": 1]),
            Self.goal("b", "Open one", type: "MidTermGoal", parent: "p", ["sort_order": 2]),
            Self.goal("c", "Other level", type: "ShortTermGoal", parent: "p"),
        ]
        try account.mirror.apply(changes, cursor: "c")
        let level = { (name: String, extra: [String: JSONValue]) -> JSONValue in
            .object(["id": .string(name), "name": .string(name)].merging(extra) { _, new in new })
        }
        try account.mirror.cache("goal-levels", [
            level("Ultimate Goal", [:]), level("Long Term Goal", maxChildren.map { ["max_children": .number(Double($0))] } ?? [:]),
            level("Mid Term Goal", ["default_deadline_offset_value": 3, "default_deadline_offset_unit": "months"]),
            level("Short Term Goal", ["description_required": true]), level("Immediate Goal", [:]),
        ])
        let app = AppModel(configuration: configuration, credentials: MemoryCredentialStore(), directory: FileManager.default.temporaryDirectory)
        app.preview(account: account, user: ["username": "someone"])
        return (app, server, GoalDetailModel(app: app, rootId: "r", goalId: "p", goals: changes.compactMap(\.data)))
    }

    private func ids(_ value: JSONValue?) -> [String] { value?.array?.compactMap(\.string) ?? [] }

    @Test func everythingChosenGoesInOneRequest() async throws {
        let (app, server, parent) = try setUp { _ in (201, [:]) }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        flow.values.name = "Voicings"
        try await flow.links.associate(["act"], groupIds: ["grp"])
        flow.addToSequence(parent.goals["b"]!)
        flow.addToSequence(parent.goals["a"]!)
        let created = try #require(await flow.submit())

        #expect(created.notice == "Goal created: Voicings" && created.next == .done)
        let sent = server.writes
        #expect(sent.map(\.path) == ["r/goals"])
        let body = try #require(sent.first?.body)
        #expect(body["id"]?.string == created.id && body["parent_id"]?.string == "p")
        #expect(ids(body["activity_ids"]) == ["act"] && ids(body["group_ids"]) == ["grp"])
        // The done sibling leads, the open one stays active, and the new goal is last.
        #expect(ids(body["sequence"]?["goal_ids"]) == ["a", "b", created.id])
        #expect(try app.account?.mirror.entity("goal", id: created.id)?.data["attributes"]?["associated_activity_ids"] == ["act"])
    }

    @Test func twoTapsMakeOneGoal() async throws {
        let (_, server, parent) = try setUp { _ in (201, [:]) }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        flow.values.name = "Voicings"
        async let first = flow.submit()
        async let second = flow.submit()
        let made = await [first, second].compactMap { $0 }
        #expect(made.count == 1 && server.writes.count == 1)
    }

    @Test func aRefusalOpensItsStepAndTheRetryKeepsTheId() async throws {
        let (app, server, parent) = try setUp { sent in
            sent.method == "GET" ? (200, [:]) : (400, ["error": "That sequence has changed", "field": "sequence", "code": "sequence_invalid"])
        }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        flow.values.name = "Voicings"
        flow.addToSequence(parent.goals["b"]!)
        #expect(await flow.submit() == nil)
        #expect(flow.step == .sequence && flow.hasError(.sequence) && flow.bannerMessages == ["That sequence has changed"])
        #expect(!flow.isCreating)
        // Nothing is left behind: not in the queue, nor shown in the tree.
        #expect(try await app.account?.log.ops().isEmpty == true)

        // Changing what was refused clears it.
        flow.leaveSequence()
        #expect(!flow.hasError(.sequence))
        server.answer { _ in (201, [:]) }
        let created = try #require(await flow.submit())
        #expect(server.writes.compactMap { $0.body?["id"]?.string } == [created.id, created.id])
    }

    @Test func aValidationErrorShowsBesideItsField() async throws {
        let (_, _, parent) = try setUp { sent in
            sent.method == "GET" ? (200, [:]) : (400, ["error": "Validation failed", "details": [["field": "deadline", "message": "Deadline is too far away"]]])
        }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        flow.values.name = "Voicings"
        flow.go(to: .completion)
        #expect(await flow.submit() == nil)
        #expect(flow.step == .details && flow.errors["deadline"] == "Deadline is too far away" && flow.bannerMessages.isEmpty)
        #expect(flow.focusRequest?.field == "deadline")
    }

    @Test func aGoalMadeWithNoSignalIsKeptWhole() async throws {
        let (app, _, parent) = try setUp { _ in throw NoSignal() }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        flow.values.name = "Voicings"
        flow.addToSequence(parent.goals["b"]!)
        try await flow.links.associate(["act"])
        let created = try #require(await flow.submit())
        #expect(created.notice == "“Voicings” is saved here and will sync when you’re online")
        let waiting = try #require(try await app.account?.log.ops().first)
        #expect(waiting.state == .pending && ids(waiting.body?["activity_ids"]) == ["act"])
        #expect(ids(waiting.body?["sequence"]?["goal_ids"]) == ["b", created.id])
        #expect(try app.account?.mirror.entity("goal", id: created.id)?.data["name"] == "Voicings")
    }

    @Test func missingDetailsAreShownNotIgnored() async throws {
        let (_, server, parent) = try setUp { _ in (201, [:]) }
        let flow = GoalCreateModel(parent: parent, type: "ShortTermGoal")
        flow.go(to: .activities)
        #expect(flow.step == .details)
        #expect(flow.errors == ["name": "Goal Name is required", "description": "This level needs a description"])
        #expect(flow.focusRequest?.field == "name")
        flow.values.name = "Voicings"
        #expect(flow.errors.keys.sorted() == ["description"])
        flow.values.description = "Why"
        flow.go(to: .completion)
        #expect(flow.step == .completion)
        flow.values.completionCondition = "activity_threshold"
        #expect(await flow.submit() == nil)
        #expect(flow.step == .completion && flow.bannerMessages == ["Finish the completion threshold, or choose Manual."])
        #expect(!flow.conditionErrors.isEmpty && server.writes.isEmpty)
    }

    @Test func aFullParentIsSaidBeforeAnythingIsTyped() async throws {
        let (_, server, parent) = try setUp(maxChildren: 3) { _ in (201, [:]) }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        #expect(flow.bannerMessages == ["“Harmony” already has 3 child goals, the most its level allows. Move, delete or raise the limit first."])
        flow.values.name = "Voicings"
        #expect(await flow.submit() == nil && server.writes.isEmpty)
    }

    @Test func anotherLevelResetsWhatNoLongerApplies() throws {
        let (_, _, parent) = try setUp { _ in (201, [:]) }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        #expect(!flow.values.deadline.isEmpty && !flow.isDirty)
        flow.values.completionCondition = "children"
        flow.nextAction = .child
        flow.addToSequence(parent.goals["b"]!)
        flow.changeLevel(to: "ImmediateGoal")
        #expect(flow.values.completionCondition == "manual" && flow.nextAction == .done && flow.sequence == nil)
        #expect(flow.levelNote == "Completion is manual again: Immediate Goals have no child goals. The sequence was cleared: it only orders goals at the same level.")
        // The level's usual deadline went with it, and comes back; one the user cleared stays cleared.
        #expect(flow.values.deadline.isEmpty && !flow.isDirty)
        flow.changeLevel(to: "MidTermGoal")
        #expect(!flow.values.deadline.isEmpty && !flow.isDirty)
        flow.values.deadline = ""
        #expect(flow.isDirty)
        flow.changeLevel(to: "ShortTermGoal")
        #expect(flow.values.deadline.isEmpty)
    }

    @Test func anActivityMadeOnTheWayIsLinkedAndMentionedWhenDiscarding() async throws {
        let (_, _, parent) = try setUp { _ in (201, [:]) }
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        #expect(!flow.isDirty && flow.discardMessage == "What you’ve entered will be lost.")
        try await flow.links.adopt(activity: ["id": "new", "name": "Scales"])
        #expect(flow.links.counts.direct == 1 && flow.eligibleActivityIds == ["new"] && flow.isDirty)
        #expect(flow.discardMessage == "What you’ve entered will be lost. Activities and groups you made stay in your library.")
    }

    @Test func aSequenceIsJoinedAtItsEndAndKeepsItsTrack() async throws {
        let (_, server, parent) = try setUp { _ in (201, [:]) }
        parent.replaceGoals([
            "p": parent.goals["p"]!,
            "a": ["id": "a", "name": "One", "type": "MidTermGoal", "completed": true, "attributes": ["parent_id": "p", "sequence_track_id": "t", "sequence_position": 1]],
            "b": ["id": "b", "name": "Two", "type": "MidTermGoal", "completed": false, "attributes": ["parent_id": "p", "sequence_track_id": "t", "sequence_position": 2]],
        ])
        let flow = GoalCreateModel(parent: parent, type: "MidTermGoal")
        flow.values.name = "Three"
        #expect(flow.joinableTracks.map(\.id) == ["t"] && flow.unsequencedSiblings.isEmpty)
        flow.join(track: "t")
        #expect(flow.joinableTracks.isEmpty)
        #expect(flow.sequenceSteps.map { GoalCreateRules.status(of: $0.id, in: flow.sequenceSteps) } == ["Done", "Active", "Waits"])
        let created = try #require(await flow.submit())
        let sequence = server.writes.first?.body?["sequence"]
        #expect(sequence?["track_id"]?.string == "t" && ids(sequence?["goal_ids"]) == ["a", "b", created.id])
    }

    // MARK: Deleting

    @Test func deletingSaysWhatWentAndUndoBringsItBack() async throws {
        let (app, server, parent) = try setUp { sent in
            switch (sent.method, sent.path) {
            case ("DELETE", "r/goals/p"): (200, ["goal_id": "p", "deletion_id": "d", "deleted_goal_count": 4, "parent_ready_to_complete": ["id": "r", "name": "Play jazz"]])
            case ("POST", "r/goal-deletions/d/restore"): (200, ["goal_id": "p", "restored_goal_count": 4, "sequence_restored": false])
            default: (200, [:])
            }
        }
        try await parent.delete(beginNext: nil)
        let toast = try #require(app.toast)
        #expect(toast.message == "“Harmony” and the 3 goals under it deleted" && toast.actionLabel == "Undo")
        #expect(toast.details == "Every child goal left in “Play jazz” is done, so it’s ready to complete.")
        await GoalDetailModel.restore(app, rootId: "r", deletionId: "d", name: "Harmony")
        #expect(app.toast?.message == "“Harmony” is back, but not in its sequence, which has changed since.")
        #expect(server.writes.map(\.path) == ["r/goals/p", "r/goal-deletions/d/restore"])
    }

    @Test func theDeletePreviewReadsAsTheWebs() {
        let preview = GoalDeletePreview([
            "descendant_count": 2, "note_count": 0, "activity_names": ["Scales"], "activity_group_names": ["Technique", "Ear"],
            "has_activity_threshold": true, "sequence_position": 2, "next_step": ["id": "n", "name": "Next up"],
        ])
        #expect(preview.impact == ["2 goals under it", "Links to activity: Scales", "Links to activity groups: Technique, Ear",
                                   "Its activity completion threshold", "Its place in a sequence (step 2)"])
        #expect(preview.nextStep == "Next up")
        #expect(preview.confirms(" Delete ") && !preview.confirms("") && !preview.confirms("delet"))
        #expect(GoalDeletePreview(["descendant_count": 0, "next_step": .null]).confirms("") == false)
    }
}
