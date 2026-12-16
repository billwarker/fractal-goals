import FractalAPI
import FractalDomain
import FractalSync
import Foundation
import Observation

/// The fractal list, as pages/Selection.jsx: every fractal the user owns, the one shown in the header
/// (the last opened, else the highest-level SMART one), and deleting one.
@MainActor
@Observable
public final class SelectionModel {
    public struct Fractal: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let type: String?
        public let isSmart: Bool
        public let createdAt: Date?
        public let goal: JSONValue
    }

    public private(set) var fractals: [Fractal] = []
    public var deleteError: String?
    let app: AppModel

    static let hierarchy = ["UltimateGoal", "LongTermGoal", "MidTermGoal", "ShortTermGoal", "ImmediateGoal"]

    public init(app: AppModel) {
        self.app = app
    }

    /// Follows the mirror while the screen is open.
    public func observe() async {
        guard let mirror = app.account?.mirror else { return }
        do {
            for try await goals in mirror.observe("goal") {
                fractals = goals.filter { ($0.data["attributes"]?["parent_id"] ?? .null).isNull }
                    .map(Self.fractal)
                    .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
            }
        } catch {}
    }

    static func fractal(_ entity: Mirror.Entity) -> Fractal {
        let created = entity.data["attributes"]?["created_at"]?.string ?? entity.data["created_at"]?.string
        return Fractal(id: entity.id, name: entity.data["name"]?.string ?? "", type: entity.data["type"]?.string,
                       isSmart: SmartGoals.isSmart(entity.data),
                       createdAt: created.flatMap(ISO8601DateFormatter().date(from:)), goal: entity.data)
    }

    /// The last fractal opened, else the highest level's SMART goal, else its first.
    public var headerFractal: Fractal? {
        if let recent = app.recentRootId, let match = fractals.first(where: { $0.id == recent }) { return match }
        for type in Self.hierarchy {
            let level = fractals.filter { $0.type == type }
            if let first = level.first { return level.first(where: \.isSmart) ?? first }
        }
        return fractals.first
    }

    public var welcomeName: String { app.user?["username"]?.string ?? "" }
    public var isAdmin: Bool { app.user?["is_admin"]?.bool ?? false }

    /// Creating a new fractal root goal (POST /fractals, online as on the web).
    /// GoalModal's root create: the fractal's root at the chosen level (Ultimate, Long Term or Medium Term), and
    /// every level's icon and colours (`level_styles`), as the web sends them.
    public func createFractal(name: String, description: String, deadline: String, type: String,
                              levelStyles: [String: JSONValue]) async throws -> String? {
        let body: [String: JSONValue] = [
            "name": .string(name),
            "description": .string(description),
            "deadline": deadline.isEmpty ? .null : .string(deadline),
            "type": .string(type),
            "parent_id": .null,
            "level_styles": .object(levelStyles),
        ]
        let created = try await OnlineAction.send(app, "POST", "fractals", body: .object(body))
        await app.syncNow()
        return created?["id"]?.string
    }

    /// Deleting needs signal: it removes everything under the fractal, which another device may be adding to.
    public func delete(_ fractal: Fractal) async -> Bool {
        guard let account = app.account else { return false }
        do {
            _ = try await account.api.request("DELETE", "fractals/\(fractal.id)")
            if app.recentRootId == fractal.id { app.rememberRecentRoot(nil) }
            await app.syncNow()
            return true
        } catch let error as APIError {
            deleteError = "Failed to delete fractal: \(error.status == nil ? "You're offline." : error.message)"
            return false
        } catch {
            deleteError = "Failed to delete fractal: \(error.localizedDescription)"
            return false
        }
    }

    public static func createdLabel(_ date: Date?) -> String {
        guard let date else { return "Created: N/A" }
        return "Created: \(date.formatted(.dateTime.year().month(.abbreviated).day()))"
    }
}
