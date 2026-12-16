import Foundation
import os

/// How long things take, for Instruments and the speed tests (planning/iphone-real-device-performance-and-
/// shared-components-2026-12-01.md P1). Each interval is a signpost (Instruments' Points of Interest, on the phone
/// too); under test, when FRACTAL_PERF_LOG names a file, each finished one is also a JSON line there:
/// `{"name":"page","detail":"goals","ms":182.4,"at":1764650000123}`. apple/scripts/perf-report.mjs reads them.
public enum Perf {
    private static let signposter = OSSignposter(subsystem: "com.fractalgoals.ios", category: .pointsOfInterest)
    /// Opened to append: the speed tests write their own lines to the same file.
    private static let log: FileHandle? = ProcessInfo.processInfo.environment["FRACTAL_PERF_LOG"].flatMap { path in
        let descriptor = Darwin.open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        return descriptor < 0 ? nil : FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
    /// Intervals begun in one place and ended in another (a tap, and the screen it leads to), by key.
    private static let open = OSAllocatedUnfairLock<[String: Interval]>(initialState: [:])
    private static let writing = OSAllocatedUnfairLock()

    public struct Interval: Sendable {
        let name: StaticString
        let detail: String
        let state: OSSignpostIntervalState
        let start: ContinuousClock.Instant
    }

    public static func begin(_ name: StaticString, _ detail: String = "") -> Interval {
        Interval(name: name, detail: detail, state: signposter.beginInterval(name, id: signposter.makeSignpostID(), "\(detail)"),
                 start: .now)
    }

    public static func end(_ interval: Interval, _ note: String = "") {
        let elapsed = ContinuousClock.now - interval.start
        signposter.endInterval(interval.name, interval.state, "\(note)")
        record(interval.name, interval.detail, elapsed, note)
    }

    /// Times `body`.
    public static func measure<T>(_ name: StaticString, _ detail: String = "", _ body: () throws -> T) rethrows -> T {
        let interval = begin(name, detail)
        defer { end(interval) }
        return try body()
    }

    /// Begins an interval that `finish(key)` ends elsewhere; a second `mark` with the same key starts it again.
    public static func mark(_ key: String, _ name: StaticString, _ detail: String = "") {
        let interval = begin(name, detail)
        open.withLock { $0[key] = interval }
    }

    /// Ends `mark(key)`'s interval, if one is open.
    public static func finish(_ key: String, _ note: String = "") {
        guard let interval = open.withLock({ $0.removeValue(forKey: key) }) else { return }
        end(interval, note)
    }

    /// Under test, a measured value of its own (a gesture's frame times): one JSON line, `ms` as given.
    public static func log(_ name: StaticString, _ detail: String, ms: Double, note: String = "") {
        record(name, detail, .nanoseconds(Int64(ms * 1_000_000)), note)
    }

    /// Whether the speed tests are reading the log (FRACTAL_PERF_LOG), for measuring that costs when nobody is.
    public static var logging: Bool { log != nil }

    private static func record(_ name: StaticString, _ detail: String, _ elapsed: Duration, _ note: String) {
        guard let log else { return }
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        let line: [String: Any] = ["name": "\(name)", "detail": detail, "note": note, "ms": (ms * 10).rounded() / 10,
                                   "at": Int(Date().timeIntervalSince1970 * 1000)]
        guard let data = try? JSONSerialization.data(withJSONObject: line) else { return }
        writing.withLock { log.write(data + Data("\n".utf8)) }
    }
}
