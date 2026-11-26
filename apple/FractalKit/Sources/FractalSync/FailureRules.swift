import FractalAPI
import Foundation

/// What to do when sending a queued change fails. Mirrors client/src/offline/outboxTransport.js and
/// outboxRetry.js; both are checked against tests/fixtures/outbox_failure_cases.json.
public enum FailureRules {
    public enum Verdict: String, Sendable { case retry, auth, reject }

    // Answers that say "not right now" and nothing about the change itself.
    static let transientStatuses: Set<Int> = [408, 429, 502, 503, 504]

    public static func verdict(_ error: APIError) -> Verdict {
        guard let status = error.status else { return .retry }
        // Waits, however long, for sign-in or for this installed app to be updated.
        if status == 401 || error.code == "client_update_required" { return .auth }
        if isWaitingForSession(error) { return .retry }
        if transientStatuses.contains(status) || status >= 500 || isInFlightClaim(error) { return .retry }
        if isAuthFailure(error) { return .auth }
        return .reject
    }

    /// A session started here while another was in progress elsewhere: it waits its turn, or for the user.
    public static func isWaitingForSession(_ error: APIError) -> Bool {
        error.status == 409 && error.code == "active_session_exists" && error.method.lowercased() == "post"
            && error.path.hasSuffix("/sessions")
    }

    /// A server error that may be caused by this change. Outages, rate limits and open claims never count.
    public static func countsTowardGivingUp(_ error: APIError) -> Bool {
        guard let status = error.status else { return false }
        return status >= 500 && !transientStatuses.contains(status)
    }

    /// About this change, not the connection or the whole server: other sessions' changes may go ahead.
    public static func isOpSpecific(_ error: APIError) -> Bool {
        countsTowardGivingUp(error) || isInFlightClaim(error) || isWaitingForSession(error)
    }

    static func isInFlightClaim(_ error: APIError) -> Bool { error.status == 409 && error.code == "idempotency_in_flight" }

    // A failed renewal or CSRF check says nothing about the change.
    static func isAuthFailure(_ error: APIError) -> Bool {
        error.path.contains("/auth/") || (error.status == 403 && error.message.range(of: "csrf", options: .caseInsensitive) != nil)
    }

    /// A create the server already holds (its answer was lost longer ago than it remembers retries).
    public static func isAlreadyCreated(_ error: APIError) -> Bool {
        error.status == 409 && error.code == "client_id_taken" && error.details["already_created"]?.bool == true
    }

    // Backoff and giving up, as outboxRetry.js.
    static let baseBackoff: TimeInterval = 1
    static let maxBackoff: TimeInterval = 60
    static let sessionWait: TimeInterval = 30
    static let maxServerFailures = 5
    static let minServerFailureAge: TimeInterval = 10 * 60
    static let maxServerFailureAge: TimeInterval = 24 * 60 * 60
    static let maxRetryAfter: TimeInterval = 5 * 60

    public struct Retry: Sendable, Equatable {
        public var giveUp: Bool
        public var nextAttemptAt: Date
        public var attempts: Int
        public var serverFailures: Int
        public var firstServerFailureAt: Date?
    }

    /// After a failed send: give up, or when to try next and what to record on the change.
    public static func planRetry(attempts: Int, serverFailures: Int, firstServerFailureAt: Date?, error: APIError,
                                 verdict: Verdict, now: Date, random: () -> Double) -> Retry {
        // Only a failure the server answered starts the clock; no signal waits forever.
        let answered = error.status != nil && verdict != .auth && !isWaitingForSession(error)
        let failures = serverFailures + (countsTowardGivingUp(error) ? 1 : 0)
        let firstFailure = firstServerFailureAt ?? (answered ? now : nil)
        let failingFor = answered ? now.timeIntervalSince(firstFailure ?? now) : 0
        if answered && (failingFor >= maxServerFailureAge || (failures >= maxServerFailures && failingFor >= minServerFailureAge)) {
            return Retry(giveUp: true, nextAttemptAt: now, attempts: attempts, serverFailures: failures,
                         firstServerFailureAt: firstFailure)
        }
        let next = attempts + 1
        let base = min(maxBackoff, baseBackoff * pow(2, Double(max(0, next - 1))))
        let backoff = base / 2 + random() * (base / 2)
        let wait = max(isWaitingForSession(error) ? sessionWait : backoff, retryAfter(error.retryAfter, now: now))
        return Retry(giveUp: false, nextAttemptAt: now.addingTimeInterval(wait), attempts: next, serverFailures: failures,
                     firstServerFailureAt: firstFailure)
    }

    /// The wait a `Retry-After` header asks for (seconds or an HTTP date), within reason; 0 without one.
    static func retryAfter(_ raw: String?, now: Date) -> TimeInterval {
        guard let raw, !raw.isEmpty else { return 0 }
        let wait: TimeInterval
        if let seconds = Double(raw) {
            wait = seconds
        } else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            wait = formatter.date(from: raw).map { $0.timeIntervalSince(now) } ?? 0
        }
        return wait > 0 ? min(wait, maxRetryAfter) : 0
    }
}
