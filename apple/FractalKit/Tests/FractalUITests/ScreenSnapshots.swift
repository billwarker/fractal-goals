import FractalAPI
import FractalFeatures
import FractalSync
import Foundation
import SwiftUI
import Testing
@testable import FractalUI

/// Renders screens with seeded data to FRACTAL_SNAPSHOT_DIR, to compare with the web's visual sweep.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["FRACTAL_SNAPSHOT_DIR"] != nil))
struct ScreenSnapshots {
    static func app() throws -> AppModel {
        let configuration = APIConfiguration(baseURL: URL(string: "https://api.test")!, build: 1, deviceName: "Preview")
        let api = APIClient(configuration: configuration, transport: URLSession.shared)
        let account = try AccountSync(userId: "u", directory: nil, api: api)
        let goal = { (id: String, name: String, type: String, smart: Bool, created: String) -> Mirror.Change in
            Mirror.Change(type: "goal", id: id, rootId: id, deleted: false, data: [
                "id": .string(id), "name": .string(name), "type": .string(type), "is_smart": .bool(smart),
                "level_name": .string(type == "UltimateGoal" ? "Ultimate Goal" : "Long Term Goal"),
                "attributes": ["parent_id": nil, "root_id": .string(id), "created_at": .string(created)],
            ])
        }
        try account.mirror.apply([
            goal("a", "Become a jazz pianist", "UltimateGoal", true, "2026-01-04T10:00:00Z"),
            goal("b", "Run a marathon", "LongTermGoal", false, "2026-03-12T10:00:00Z"),
        ], cursor: "c")
        let app = AppModel(configuration: configuration, credentials: MemoryCredentialStore(),
                           directory: FileManager.default.temporaryDirectory)
        app.preview(account: account, user: ["username": "browser_user"])
        return app
    }

    func render(_ view: some View, _ name: String, dark: Bool) throws {
        let renderer = ImageRenderer(content: view.frame(width: 390, height: 844)
            .environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FRACTAL_SNAPSHOT_DIR"]!)
        let url = folder.appending(path: "\(name)-\(dark ? "dark" : "light").png")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    @Test func goals() async throws {
        let app = try Self.app()
        let child = { (id: String, name: String, parent: String, type: String, extra: [String: JSONValue]) -> Mirror.Change in
            var data: [String: JSONValue] = [
                "id": .string(id), "name": .string(name), "type": .string(type), "is_smart": false,
                "attributes": ["parent_id": .string(parent), "root_id": "a", "created_at": "2026-09-01T10:00:00Z", "sort_order": 0],
            ]
            data.merge(extra) { _, new in new }
            return Mirror.Change(type: "goal", id: id, rootId: "a", deleted: false, data: .object(data))
        }
        try app.account!.mirror.apply([
            child("l1", "Learn 200 standards", "a", "LongTermGoal", ["deadline": "2027-06-01T00:00:00Z", "is_smart": true]),
            child("m1", "Comp through ii-V-I in all keys", "l1", "MidTermGoal", ["deadline": "2026-12-01T00:00:00Z"]),
            child("s1", "Shell voicings", "m1", "ShortTermGoal", ["completed": true, "completed_at": "2026-11-02T10:00:00Z"]),
            child("s2", "Rootless voicings", "m1", "ShortTermGoal", [:]),
            child("l2", "Play a gig", "a", "LongTermGoal", [:]),
        ], cursor: "c2")
        let model = GoalsModel(app: app, rootId: "a")
        let observing = Task { await model.observe() }
        for _ in 0..<50 where (model.tree?.nodes.count ?? 0) < 6 { try await Task.sleep(for: .milliseconds(20)) }
        observing.cancel()
        for dark in [true, false] {
            try render(GoalsView(model: model, path: .constant([]), scrolls: false).environment(app), "goals", dark: dark)
        }
    }

    @Test func sessions() async throws {
        let app = try Self.app()
        let now = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))
        let earlier = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3 * 86_400))
        try app.account!.mirror.apply([
            Mirror.Change(type: "session", id: "s1", rootId: "a", deleted: false, data: [
                "id": "s1", "name": "Evening practice", "session_start": .string(now), "total_duration_seconds": 1934,
                "completed": false, "is_paused": false, "notes": [["id": "n"]],
                "attributes": ["session_data": ["template_name": "Comping drill", "template_color": "#8b6fff"]],
                "session_goals": [["id": "g", "name": "Shell voicings", "type": "ShortTermGoal"]],
            ]),
            Mirror.Change(type: "session", id: "s2", rootId: "a", deleted: false, data: [
                "id": "s2", "name": "Quick Session", "session_start": .string(earlier), "total_duration_seconds": 3725,
                "completed": true,
            ]),
        ], cursor: "c3")
        let model = SessionsModel(app: app, rootId: "a")
        let observing = Task { await model.observe() }
        for _ in 0..<50 where model.cards.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        observing.cancel()
        #expect(model.cards.map(\.id) == ["s1", "s2"])
        #expect(model.cards[1].duration == "1:02:05")
        try render(SessionsView(model: model, path: .constant([]), scrolls: false).environment(app), "sessions", dark: true)
    }

    @Test func notes() async throws {
        let app = try Self.app()
        let recent = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-600))
        try app.account!.mirror.apply([
            Mirror.Change(type: "note", id: "n1", rootId: "a", deleted: false, data: [
                "id": "n1", "created_at": .string(recent), "note_type": "session_note", "context_type": "session",
                "content": "Shells felt **solid** today. Next: rootless voicings in *Eb*.", "carry_forward": "pending",
            ]),
            Mirror.Change(type: "note", id: "n2", rootId: "a", deleted: false, data: [
                "id": "n2", "created_at": "2026-11-02T10:00:00Z", "note_type": "goal_completion_note", "context_type": "goal",
                "content": "Done: all twelve keys.",
            ]),
        ], cursor: "c4")
        let model = NotesModel(app: app, rootId: "a")
        let observing = Task { await model.observe() }
        for _ in 0..<50 where model.total < 2 { try await Task.sleep(for: .milliseconds(20)) }
        observing.cancel()
        try render(NotesView(model: model, path: .constant([]), scrolls: false).environment(app), "notes", dark: true)
    }

    @Test func selection() async throws {
        let app = try Self.app()
        let model = SelectionModel(app: app)
        let observing = Task { await model.observe() }
        for _ in 0..<50 where model.fractals.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        observing.cancel()
        for dark in [true, false] {
            try render(SelectionView(model: model, path: .constant([]), scrolls: false).environment(app), "selection", dark: dark)
        }
    }
}
