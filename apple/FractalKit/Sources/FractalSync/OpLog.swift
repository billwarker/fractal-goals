import FractalAPI
import Foundation
import GRDB
import Synchronization

/// A change a screen asks for. It is saved before anything is sent, and shown from then on.
public struct OpDraft: Sendable {
    public var scope: String?
    public var kind: String
    public var method: String
    public var path: String
    public var body: JSONValue?
    public var effects: [Effect]
    public var entityIds: [String]
    public var creates: [String]
    /// A newer change with the same key replaces an unsent older one (a value typed again, say).
    public var coalesceKey: String?
    /// Deleting these makes queued, unsent edits to them pointless.
    public var supersedes: [String]

    public init(scope: String?, kind: String, method: String, path: String, body: JSONValue? = nil,
                effects: [Effect] = [], entityIds: [String] = [], creates: [String] = [], coalesceKey: String? = nil,
                supersedes: [String] = []) {
        self.scope = scope
        self.kind = kind
        self.method = method
        self.path = path
        self.body = body
        self.effects = effects
        self.entityIds = entityIds
        self.creates = creates
        self.coalesceKey = coalesceKey
        self.supersedes = supersedes
    }
}

/// The server's clock, as last seen, so times this device records (when a set was logged, when an edit
/// was made) are sent in the server's terms.
public final class ServerClock: Sendable {
    private let offset = Mutex(0.0)

    public init() {}

    public func observe(_ response: APIResponse, sentAt: Date, now: Date = Date()) {
        guard let server = response.serverDate else { return }
        // The Date header has whole seconds; the middle of the round trip is the best guess for it.
        let local = sentAt.addingTimeInterval(now.timeIntervalSince(sentAt) / 2)
        offset.withLock { $0 = server.timeIntervalSince(local) }
    }

    public var seconds: TimeInterval { offset.withLock { $0 } }

    /// The body with `occurred_at` and `_edited_at` moved onto the server's clock. Differences under
    /// two seconds are the Date header's rounding, not skew.
    func correct(_ body: JSONValue?) -> JSONValue? {
        let shift = seconds
        guard abs(shift) >= 2, case .object(var fields)? = body else { return body }
        for key in ["occurred_at", "_edited_at"] {
            guard let text = fields[key]?.string, let date = ISO8601.parse(text) else { continue }
            fields[key] = .string(ISO8601.format(date.addingTimeInterval(shift)))
        }
        return .object(fields)
    }
}

/// The queue of unsent changes: saved first, sent in order within each scope, each with the same
/// `Idempotency-Key` on every retry. Ports client/src/offline/outbox.js (ADR 0004); one process owns
/// it, so it needs no cross-tab locks or leases.
public actor OpLog {
    public enum Event: Sendable, Equatable {
        case drained(count: Int)
        case rejected(kind: String, status: Int?, code: String?)
        case expired(count: Int)
        case pausedForAuth
    }

    static let rejectedLifetime: TimeInterval = 7 * 24 * 60 * 60

    let mirror: Mirror
    private let api: APIClient
    private let clock: ServerClock
    private let now: @Sendable () -> Date
    private let random: @Sendable () -> Double
    private let isOnline: @Sendable () -> Bool
    private let onEvent: @Sendable (Event) -> Void

    private(set) public var pausedForAuth = false
    private var holdUntil = Date.distantPast
    private var draining: Task<Void, Never>?
    private var drainAgain = false
    private var wake: Task<Void, Never>?
    private var sentSinceDrained = 0
    private var sending: String?

    public init(mirror: Mirror, api: APIClient, clock: ServerClock, now: @escaping @Sendable () -> Date = Date.init,
                random: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
                isOnline: @escaping @Sendable () -> Bool = { true },
                onEvent: @escaping @Sendable (Event) -> Void = { _ in }) {
        self.mirror = mirror
        self.api = api
        self.clock = clock
        self.now = now
        self.random = random
        self.isOnline = isOnline
        self.onEvent = onEvent
    }

    // MARK: Saving

    /// Saves the change, with whatever it replaces, in one transaction, then starts sending.
    /// Returns its id. Once this returns, the change is on disk and shown.
    @discardableResult
    public func submit(_ draft: OpDraft) throws -> String {
        let opId = UUID().uuidString.lowercased()
        let created = now()
        let inFlight = sending
        try mirror.write { db in
            let stored = try QueuedOp.all(db)
            // The server may already be applying the one in flight; a newer value follows it.
            let unsent = { (op: QueuedOp) in op.state == .pending && op.opId != inFlight }
            let coalesced = draft.coalesceKey.map { key in stored.filter { unsent($0) && $0.coalesceKey == key } } ?? []
            let superseded = draft.supersedes.isEmpty ? [] : stored.filter { op in
                unsent(op) && op.entityIds.contains(where: draft.supersedes.contains)
            }
            // Deleting what the server never saw: nothing needs sending at all.
            let cancelled = superseded.contains { $0.creates.contains(where: draft.supersedes.contains) }
            if !cancelled {
                let highest = try Int64.fetchOne(db, sql: "SELECT MAX(seq) FROM ops") ?? 0
                let op = QueuedOp(
                    opId: opId, seq: max(highest + 1, Int64(created.timeIntervalSince1970 * 1000)), scope: draft.scope,
                    kind: draft.kind, method: draft.method, path: draft.path, body: draft.body, bodyPrepared: false,
                    idempotencyKey: UUID().uuidString.lowercased(),
                    entityIds: Array(Set(draft.entityIds + draft.creates)).sorted(), creates: draft.creates,
                    effects: draft.effects, coalesceKey: draft.coalesceKey, state: .pending, attempts: 0,
                    serverFailures: 0, firstServerFailureAt: nil, nextAttemptAt: .distantPast, lastError: nil,
                    createdAt: created, ackedGeneration: nil, rejectedAt: nil)
                try op.insert(db)
            }
            for op in coalesced + superseded { _ = try op.delete(db) }
        }
        start()
        return opId
    }

    // MARK: Sending

    /// Sends what is due, unless a drain is already running (then it runs again once that one ends).
    public func start() {
        if draining != nil {
            drainAgain = true
            return
        }
        draining = Task { await self.runDrains() }
    }

    /// Waits for the current drain, for callers (and tests) that need the queue settled.
    public func drain() async {
        start()
        await draining?.value
    }

    private func runDrains() async {
        repeat {
            drainAgain = false
            await drainOnce()
        } while drainAgain && !pausedForAuth && isOnline()
        draining = nil
    }

    private func drainOnce() async {
        while !Task.isCancelled {
            guard !pausedForAuth, isOnline() else { return }
            if holdUntil > now() {
                schedule(at: holdUntil)
                return
            }
            let ready: (head: QueuedOp?, wakeAt: Date?)
            do {
                ready = QueueOrder.nextReady(try mirror.read(QueuedOp.all), now: now())
            } catch {
                schedule(at: now().addingTimeInterval(5))
                return
            }
            guard var op = ready.head else {
                if let wakeAt = ready.wakeAt { schedule(at: wakeAt) }
                return
            }
            if !op.bodyPrepared {
                // Fixed once: the server compares a retry's body with the first attempt's.
                op.body = clock.correct(op.body)
                op.bodyPrepared = true
                let prepared = op
                guard (try? mirror.write { db in try prepared.update(db) }) != nil else { return }
            }
            let sentAt = now()
            sending = op.opId
            defer { sending = nil }
            do {
                let response = try await api.request(op.method, op.path, body: try op.body?.data(),
                                                      headers: ["Idempotency-Key": op.idempotencyKey])
                clock.observe(response, sentAt: sentAt, now: now())
                try acknowledge(op)
            } catch let error as APIError where FailureRules.isAlreadyCreated(error) {
                try? acknowledge(op)
            } catch let error as APIError {
                guard let goOn = try? failed(op, error) else {
                    schedule(at: now().addingTimeInterval(5))
                    return
                }
                if !goOn { return }
            } catch is CancellationError {
                return
            } catch {
                schedule(at: now().addingTimeInterval(5))
                return
            }
        }
    }

    private func acknowledge(_ op: QueuedOp) throws {
        holdUntil = .distantPast
        try mirror.write { db in
            let generation = (try Int64.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'ack_generation'") ?? 0) + 1
            try Mirror.setMeta(db, "ack_generation", String(generation))
            try db.execute(sql: "UPDATE ops SET state = 'acked', acked_generation = ? WHERE op_id = ?",
                           arguments: [generation, op.opId])
        }
        sentSinceDrained += 1
        if (try? mirror.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM ops WHERE state = 'pending'") }) == 0 {
            onEvent(.drained(count: sentSinceDrained))
            sentSinceDrained = 0
        }
    }

    /// Records a failed send. Returns whether to go on to the next change.
    private func failed(_ op: QueuedOp, _ error: APIError) throws -> Bool {
        let verdict = FailureRules.verdict(error)
        let details = error.details
        // A validation error lists what failed; its first entry says more than the summary does.
        let invalid = details["details"]?.array?.first
        let described = QueuedOp.StoredError(status: error.status, code: error.code, message: invalid?["message"]?.string ?? error.message,
                                             activeSession: FailureRules.isWaitingForSession(error) ? details["active_session"] : nil,
                                             field: invalid?["field"]?.string ?? details["field"]?.string)
        if verdict == .reject {
            try reject(op, described)
            return true
        }
        let retry = FailureRules.planRetry(attempts: op.attempts, serverFailures: op.serverFailures,
                                           firstServerFailureAt: op.firstServerFailureAt, error: error,
                                           verdict: verdict, now: now(), random: random)
        if retry.giveUp {
            try reject(op, .init(status: error.status, code: "retry_exhausted",
                                 message: "The server kept failing to save this change (\(error.message))"))
            return true
        }
        var updated = op
        updated.attempts = retry.attempts
        updated.serverFailures = retry.serverFailures
        updated.firstServerFailureAt = retry.firstServerFailureAt
        // Paused for sign-in, it goes as soon as sign-in is renewed.
        updated.nextAttemptAt = verdict == .auth ? now() : retry.nextAttemptAt
        updated.lastError = described
        let stored = updated
        try mirror.write { db in try stored.update(db) }
        if verdict == .auth {
            pausedForAuth = true
            onEvent(.pausedForAuth)
            return false
        }
        // The connection or the whole server is down: everything waits. Otherwise only this scope does.
        if !FailureRules.isOpSpecific(error) {
            holdUntil = retry.nextAttemptAt
            schedule(at: retry.nextAttemptAt)
            return false
        }
        return true
    }

    /// Sends the change to review, with every later change that needs what it created.
    private func reject(_ op: QueuedOp, _ error: QueuedOp.StoredError) throws {
        let rejectedAt = now()
        try mirror.write { db in
            var queue = [(op, error)]
            while let (next, reason) = queue.popLast() {
                var rejected = next
                rejected.state = .rejected
                rejected.lastError = reason
                rejected.rejectedAt = rejectedAt
                try rejected.update(db)
                guard !next.creates.isEmpty else { continue }
                for dependent in try QueuedOp.all(db) where dependent.seq > next.seq && dependent.state == .pending
                    && dependent.entityIds.contains(where: next.creates.contains) {
                    queue.append((dependent, .init(status: nil, code: "dependency_rejected",
                                                   message: "An earlier change this depends on could not be saved")))
                }
            }
        }
        onEvent(.rejected(kind: op.kind, status: error.status, code: error.code))
    }

    private func schedule(at date: Date) {
        wake?.cancel()
        let delay = max(0, date.timeIntervalSince(now()))
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.start()
        }
    }

    // MARK: Review

    /// Sign-in was renewed: send again.
    public func resumeAfterAuth() {
        guard pausedForAuth else { return }
        pausedForAuth = false
        start()
    }

    /// The user asked: send what is waiting now, skipping any backoff.
    public func retryNow() throws {
        holdUntil = .distantPast
        try mirror.write { db in
            try db.execute(sql: "UPDATE ops SET next_attempt_at = 0 WHERE state = 'pending'")
        }
        start()
    }

    /// A refused change, tried again from a fresh start.
    public func retry(_ opId: String) throws {
        try mirror.write { db in
            try db.execute(sql: """
                UPDATE ops SET state = 'pending', last_error = NULL, attempts = 0, next_attempt_at = 0,
                    server_failures = 0, first_server_failure_at = NULL, rejected_at = NULL
                WHERE op_id = ? AND state = 'rejected'
                """, arguments: [opId])
        }
        start()
    }

    public func discard(_ opId: String) throws {
        _ = try mirror.write { db in try QueuedOp.deleteOne(db, key: opId) }
    }

    /// Refused changes not reviewed within a week are dropped, so they can't linger forever.
    public func expireRejected() throws {
        let cutoff = now().addingTimeInterval(-Self.rejectedLifetime).timeIntervalSince1970
        let count = try mirror.write { db -> Int in
            try db.execute(sql: "DELETE FROM ops WHERE state = 'rejected' AND COALESCE(rejected_at, created_at) <= ?",
                           arguments: [cutoff])
            return db.changesCount
        }
        if count > 0 { onEvent(.expired(count: count)) }
    }

    public func ops() throws -> [QueuedOp] { try mirror.read(QueuedOp.all) }

    public func hasPending(scope: String? = nil) throws -> Bool {
        try ops().contains { $0.state == .pending && (scope == nil || $0.scope == scope) }
    }
}

/// ISO 8601 with or without fractional seconds, as the web sends and the server answers.
enum ISO8601 {
    static func parse(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
