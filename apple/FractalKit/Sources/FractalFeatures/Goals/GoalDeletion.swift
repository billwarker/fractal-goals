import FractalAPI
import FractalDomain
import Foundation

/// What deleting a goal would take with it, as the server counts it (GET …/delete-preview).
public struct GoalDeletePreview: Equatable, Sendable {
    public let descendantCount: Int
    public let nextStep: String?
    /// GoalDeleteConfirmSubView's impactList, in its words.
    public let impact: [String]

    public init(_ answer: JSONValue) {
        let count = { (key: String) in answer[key]?.number.map { Int($0) } ?? 0 }
        let names = { (key: String) in answer[key]?.array?.compactMap(\.string) ?? [] }
        descendantCount = count("descendant_count")
        nextStep = answer["next_step"]?["name"]?.string
        let notes = count("note_count"), activities = names("activity_names"), groups = names("activity_group_names")
        var items: [String] = []
        if descendantCount > 0 { items.append("\(descendantCount) \(descendantCount == 1 ? "goal" : "goals") under it") }
        if notes > 0 { items.append(NoteCategories.notesPhrase(notes)) }
        if !activities.isEmpty { items.append("Links to \(activities.count == 1 ? "activity" : "activities"): \(activities.joined(separator: ", "))") }
        if !groups.isEmpty { items.append("Links to activity \(groups.count == 1 ? "group" : "groups"): \(groups.joined(separator: ", "))") }
        if answer["has_activity_threshold"]?.bool == true { items.append("Its activity completion threshold") }
        if let position = answer["sequence_position"]?.number { items.append("Its place in a sequence (step \(Int(position)))") }
        impact = items
    }

    /// Whether what was typed confirms a deletion that takes other goals too.
    public func confirms(_ typed: String) -> Bool {
        descendantCount == 0 || typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "delete"
    }
}

extension GoalDetailModel {
    /// The fractal's own goal: it is deleted with the fractal, not as a goal.
    public var isRoot: Bool { goalId == rootId }

    public func deletePreview() async throws -> GoalDeletePreview {
        guard let api = app.account?.api else { throw OnlineAction.Failure(message: OnlineAction.offlineMessage, offline: true) }
        return GoalDeletePreview(try await api.get("\(rootId)/goals/\(goalId)/delete-preview", as: JSONValue.self))
    }

    /// Deletes the goal and says so, with Undo.
    public func delete(beginNext: Bool?) async throws {
        let name = name
        let answer = try await OnlineAction.send(app, "DELETE", "\(rootId)/goals/\(goalId)",
                                                 query: beginNext == false ? ["begin_next": "false"] : [:])
        guard let deletionId = answer?["deletion_id"]?.string else {
            app.show(Toast(message: "“\(name)” deleted"))
            return
        }
        let app = app, rootId = rootId
        app.show(Toast(message: Self.deletedMessage(name: name, deletedCount: answer?["deleted_goal_count"]?.number.map { Int($0) } ?? 1),
                       details: answer?["parent_ready_to_complete"]?["name"]?.string.map {
                           "Every child goal left in “\($0)” is done, so it’s ready to complete."
                       },
                       actionLabel: "Undo", duration: .seconds(12)) {
            Task { await Self.restore(app, rootId: rootId, deletionId: deletionId, name: name) }
        })
    }

    nonisolated static func deletedMessage(name: String, deletedCount: Int) -> String {
        let under = deletedCount - 1
        return "“\(name)”\(under > 0 ? " and the \(under) \(under == 1 ? "goal" : "goals") under it" : "") deleted"
    }

    static func restore(_ app: AppModel, rootId: String, deletionId: String, name: String) async {
        do {
            let answer = try await OnlineAction.send(app, "POST", "\(rootId)/goal-deletions/\(deletionId)/restore")
            app.show(Toast(message: answer?["sequence_restored"]?.bool == false
                           ? "“\(name)” is back, but not in its sequence, which has changed since." : "“\(name)” restored"))
        } catch {
            app.show(Toast(message: "Couldn’t restore “\(name)”: \(OnlineAction.message(error))"))
        }
    }
}
