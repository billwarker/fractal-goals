import FractalAPI
import FractalSync
import Foundation
import Observation

/// SessionSyncIndicator.jsx: where a session's (or every) queued change is — on the device, syncing,
/// retrying, waiting on another session, needing sign-in, synced, or refused and waiting for review.
public enum SyncStatus {
    public enum Tone: Sendable { case muted, warning, danger, success }

    public struct Line: Sendable, Equatable {
        public let tone: Tone
        public let label: String
        public let detail: String?
        public let offerRetryNow: Bool
        public let finishSession: JSONValue?
        public let reviewable: Bool
    }

    static let day: TimeInterval = 24 * 60 * 60
    static let oldPending: TimeInterval = 5 * day
    static let stalledAfter: TimeInterval = 2 * 60
    public static let rejectedLifetime: TimeInterval = 7 * day

    static func plural(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }

    /// describeRetryReason.
    static func retryReason(_ error: QueuedOp.StoredError?) -> String {
        guard let status = error?.status else { return "no answer from the server" }
        if error?.code == "idempotency_in_flight" { return "the server is still saving it" }
        if status == 429 { return "the server asked to slow down" }
        return "server error \(status)"
    }

    /// The indicator's line, or nil when there's nothing to say.
    public static func line(ops: [QueuedOp], scope: String?, online: Bool, pausedForAuth: Bool, now: Date,
                            justSynced: Bool) -> Line? {
        let mine = ops.filter { scope == nil || $0.scope == scope }
        let pending = mine.filter { $0.state == .pending }.sorted { $0.seq < $1.seq }
        let rejected = mine.filter { $0.state == .rejected }
        let changes = plural(pending.count, "change")
        let oldest = pending.map(\.createdAt).min()
        let stalled = oldest.map { now.timeIntervalSince($0) > stalledAfter } ?? false
        let head = pending.first
        if !rejected.isEmpty {
            return Line(tone: .danger, label: "\(plural(rejected.count, "change")) couldn't sync", detail: nil, offerRetryNow: false,
                        finishSession: nil, reviewable: true)
        }
        if pausedForAuth && !pending.isEmpty {
            return Line(tone: .warning, label: "Sign in again to sync \(changes)", detail: nil, offerRetryNow: false, finishSession: nil, reviewable: false)
        }
        if !online {
            guard !pending.isEmpty else {
                return Line(tone: .warning, label: "Offline · changes will save on this device", detail: nil, offerRetryNow: false,
                            finishSession: nil, reviewable: false)
            }
            let old = oldest.map { now.timeIntervalSince($0) > oldPending } ?? false
            return Line(tone: .warning, label: "Offline · \(changes) saved on this device",
                        detail: old ? "connect soon: timings older than 7 days can’t be saved" : nil, offerRetryNow: false,
                        finishSession: nil, reviewable: false)
        }
        if let head, let active = head.lastError?.activeSession {
            return Line(tone: .warning, label: "Waiting: “\(active["name"]?.string ?? "another session")” is still in progress", detail: nil,
                        offerRetryNow: false, finishSession: active, reviewable: false)
        }
        if let head, head.nextAttemptAt > now {
            let seconds = max(1, Int(ceil(head.nextAttemptAt.timeIntervalSince(now))))
            return Line(tone: stalled ? .warning : .muted, label: "Retrying \(changes) in \(seconds) s", detail: retryReason(head.lastError),
                        offerRetryNow: true, finishSession: nil, reviewable: false)
        }
        if !pending.isEmpty {
            return Line(tone: stalled ? .warning : .muted, label: stalled ? "Still syncing \(changes)…" : "Syncing \(changes)…", detail: nil,
                        offerRetryNow: stalled, finishSession: nil, reviewable: false)
        }
        if justSynced {
            return Line(tone: .success, label: "All changes synced", detail: nil, offerRetryNow: false, finishSession: nil, reviewable: false)
        }
        return nil
    }

    /// describeOp: what a queued change was, in a few words.
    public static func describe(_ op: QueuedOp) -> String {
        let body = op.body
        switch op.kind {
        case "session.start": return "Started session"
        case "session.instance.update": return "Activity values"
        case "session.activity.add": return "Added activity"
        case "session.activity.remove": return "Removed activity"
        case "session.timer":
            if op.path.hasSuffix("/start") { return "Started timer" }
            if op.path.hasSuffix("/complete") { return "Completed activity" }
            return "Reset timer"
        case "session.pause": return "Paused session"
        case "session.resume": return "Resumed session"
        case "session.update":
            if body?["completed"]?.bool == true { return "Completed session" }
            if body?["completed"]?.bool == false { return "Reopened session" }
            return "Session layout"
        case "session.note.create", "record.note.create":
            return body?["content"]?.string.map { "Note: “\($0.prefix(40))”" } ?? "New note"
        case "session.note.update", "record.note.update": return "Edited note"
        case "session.note.delete", "record.note.delete": return "Deleted note"
        case "session.circuit.run":
            if op.method == "DELETE" { return "Removed circuit" }
            if op.path.hasSuffix("/start") { return "Started circuit" }
            if op.path.hasSuffix("/complete") { return "Completed circuit" }
            return "Reset circuit"
        case "session.circuit.member": return "Circuit result"
        case "session.circuit.create": return "Added circuit"
        case "session.circuit.round.add": return "Added circuit round"
        case "session.circuit.round.remove": return "Removed circuit round"
        case "session.circuit.cascade": return "Circuit values"
        case "session.circuit.tag": return "Circuit tags"
        case "session.instance.tags": return "Activity tags"
        case "session.set.tags": return "Set tags"
        case "session.instance.progress-comparison": return "Progress comparison"
        case "session.instance.progress-chart": return "Progress chart"
        case "session.instance.goal-link": return op.method == "DELETE" ? "Removed goal link" : "Linked goal"
        case "record.goal.create": return body?["name"]?.string.map { "New goal: \($0)" } ?? "New goal"
        case "record.goal.update": return "Edited goal"
        case "record.template.create": return body?["name"]?.string.map { "New template: \($0)" } ?? "New template"
        case "record.template.update": return "Edited template"
        case "session.quick.complete": return "Completed quick session"
        default: return "Change"
        }
    }

    /// describeExpiry: when an unreviewed refused change is dropped.
    public static func expiry(_ op: QueuedOp, now: Date) -> String {
        let left = (op.rejectedAt ?? op.createdAt).addingTimeInterval(rejectedLifetime).timeIntervalSince(now)
        let days = Int(ceil(left / day))
        return days <= 1 ? "Discarded within a day" : "Discarded in \(days) days"
    }
}

/// The indicator's live state for one scope.
@MainActor
@Observable
public final class SyncStatusModel {
    public let scope: String?
    public private(set) var line: SyncStatus.Line?
    /// A refused change for the review sheet.
    public struct Refused: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let reason: String
        public let expiry: String
    }

    public private(set) var refused: [Refused] = []
    private var lastPending = 0
    private var syncedUntil: Date?
    let app: AppModel

    public init(app: AppModel, scope: String?) {
        self.app = app
        self.scope = scope
    }

    /// Re-reads the queue every second while shown.
    public func run() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func refresh() async {
        guard let log = app.account?.log else { line = nil; return }
        let ops = (try? await log.ops()) ?? []
        let paused = await log.pausedForAuth
        let pending = ops.filter { ($0.scope == scope || scope == nil) && $0.state == .pending }.count
        // "All changes synced" shows briefly after the queue drains.
        if lastPending > 0 && pending == 0 { syncedUntil = Date().addingTimeInterval(2.5) }
        lastPending = pending
        let now = Date()
        refused = ops.filter { ($0.scope == scope || scope == nil) && $0.state == .rejected }.map {
            Refused(id: $0.opId, title: SyncStatus.describe($0), reason: $0.lastError?.message ?? "Rejected by the server",
                    expiry: SyncStatus.expiry($0, now: now))
        }
        line = SyncStatus.line(ops: ops, scope: scope, online: app.isOnline, pausedForAuth: paused, now: Date(),
                               justSynced: (syncedUntil ?? .distantPast) > Date())
    }

    public func retryNow() async {
        try? await app.account?.log.retryNow()
        await app.syncNow()
        await refresh()
    }

    public func retry(_ opId: String) async {
        try? await app.account?.log.retry(opId)
        await app.syncNow()
        await refresh()
    }

    public func discard(_ opId: String) async {
        try? await app.account?.log.discard(opId)
        await app.refreshQueueCounts()
        await refresh()
    }

    /// "Finish it": complete the other session, then send what waited for it.
    public func finish(_ session: JSONValue) async throws {
        guard let id = session["id"]?.string, let rootId = session["root_id"]?.string ?? session["rootId"]?.string else { return }
        _ = try await OnlineAction.send(app, "PUT", "\(rootId)/sessions/\(id)", body: ["completed": true])
        await retryNow()
    }
}
