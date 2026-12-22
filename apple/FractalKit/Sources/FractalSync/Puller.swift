import FractalAPI
import Foundation
import GRDB

/// Brings the mirror up to date: a first download page by page, then the change feed from its cursor
/// (ADR 0005). One pull at a time. One asked for while another runs follows it, as the one running may already have read past
/// what the caller just changed; every such caller shares that next pull.
public actor Puller {
    public struct Progress: Sendable, Equatable {
        /// Entities downloaded so far in a first download; nil while reading changes.
        public var downloaded: Int?
    }

    let mirror: Mirror
    private let api: APIClient
    private let clock: ServerClock
    private let pageSize: Int
    private let onProgress: @Sendable (Progress) -> Void
    private var running: Task<Void, any Error>?
    /// Waiting for `running` to end.
    private var next: Task<Void, any Error>?

    public init(mirror: Mirror, api: APIClient, clock: ServerClock, pageSize: Int = 200,
                onProgress: @escaping @Sendable (Progress) -> Void = { _ in }) {
        self.mirror = mirror
        self.api = api
        self.clock = clock
        self.pageSize = pageSize
        self.onProgress = onProgress
    }

    public func pull() async throws {
        if let next { return try await next.value }
        guard let running else { return try await start().value }
        let following = Task {
            _ = await running.result
            next = nil
            try await start().value
        }
        next = following
        try await following.value
    }

    private func start() -> Task<Void, any Error> {
        let task = Task {
            // Cleared before anyone waiting on this resumes.
            defer { running = nil }
            try await run()
        }
        running = task
        return task
    }

    private func run() async throws {
        // Changes saved before this pull began are in what it reads, so their overlays can go after it.
        let generation = try mirror.read { db in
            Int64(try Mirror.meta(db, "ack_generation") ?? "0") ?? 0
        }
        if try mirror.cursor == nil {
            try await snapshot()
        } else {
            do {
                try await changes()
            } catch let error as APIError where error.status == 410 {
                // Too far behind, or the server was restored: start again from a snapshot. The queue stays.
                try mirror.resetCursor()
                try await snapshot()
            }
        }
        try mirror.write { db in
            try db.execute(sql: "DELETE FROM ops WHERE state = 'acked' AND acked_generation <= ?", arguments: [generation])
        }
    }

    private func snapshot(restarted: Bool = false) async throws {
        var page = try mirror.snapshotPage.flatMap { $0.isEmpty ? nil : $0 }
        var downloaded = try mirror.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM staging") ?? 0 }
        onProgress(Progress(downloaded: downloaded))
        while true {
            var query = ["limit": String(pageSize)]
            if let page { query["page"] = page }
            let sentAt = Date()
            let response: APIResponse
            do {
                let timing = Perf.begin("sync.page", "snapshot")
                defer { Perf.end(timing) }
                response = try await api.request("GET", "sync/snapshot", query: query)
            } catch let error as APIError where error.status == 410 && !restarted {
                // The server's history changed under the download: begin it again.
                try mirror.resetCursor()
                return try await snapshot(restarted: true)
            }
            clock.observe(response, sentAt: sentAt)
            let body = try JSONDecoder().decode(SnapshotPage.self, from: response.data)
            try Perf.measure("sync.apply", "\(body.changes.count)") { try mirror.stage(body.changes, nextPage: body.nextPage) }
            downloaded += body.changes.count
            onProgress(Progress(downloaded: downloaded))
            if let cursor = body.cursor {
                try mirror.finishSnapshot(cursor: cursor)
                onProgress(Progress(downloaded: nil))
                return
            }
            guard let next = body.nextPage else { throw APIError(status: 200, message: "Snapshot ended without a cursor",
                                                                  method: "GET", path: "sync/snapshot") }
            page = next
        }
    }

    private func changes() async throws {
        while true {
            guard let cursor = try mirror.cursor else { return }
            let sentAt = Date()
            let response = try await api.request("GET", "sync/changes", query: ["cursor": cursor, "limit": String(pageSize)])
            clock.observe(response, sentAt: sentAt)
            let body = try JSONDecoder().decode(ChangesPage.self, from: response.data)
            try Perf.measure("sync.apply", "\(body.changes.count)") { try mirror.apply(body.changes, cursor: body.cursor) }
            if !body.hasMore { return }
        }
    }

    struct SnapshotPage: Decodable {
        var changes: [Mirror.Change]
        var nextPage: String?
        var cursor: String?

        enum CodingKeys: String, CodingKey {
            case changes, cursor
            case nextPage = "next_page"
        }
    }

    struct ChangesPage: Decodable {
        var changes: [Mirror.Change]
        var cursor: String
        var hasMore: Bool

        enum CodingKeys: String, CodingKey {
            case changes, cursor
            case hasMore = "has_more"
        }
    }
}
