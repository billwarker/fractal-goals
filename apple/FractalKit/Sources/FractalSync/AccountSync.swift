import FractalAPI
import Foundation

/// One signed-in user's sync: their mirror, queue and puller. Signing out (or being signed out) wipes
/// the mirror, so nothing of theirs stays on the device.
public final class AccountSync: Sendable {
    public let userId: String
    public let mirror: Mirror
    public let log: OpLog
    public let puller: Puller
    public let clock: ServerClock
    /// Signed in as this user, for the reads the feed doesn't carry.
    public let api: APIClient

    public init(userId: String, directory: URL?, api: APIClient, isOnline: @escaping @Sendable () -> Bool = { true },
                onEvent: @escaping @Sendable (OpLog.Event) -> Void = { _ in },
                onProgress: @escaping @Sendable (Puller.Progress) -> Void = { _ in }) throws {
        self.userId = userId
        let path = try directory.map { directory -> String in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return Self.file(userId, in: directory).path
        }
        mirror = try Mirror(userId: userId, path: path)
        clock = ServerClock()
        self.api = api
        log = OpLog(mirror: mirror, api: api, clock: clock, isOnline: isOnline, onEvent: onEvent)
        puller = Puller(mirror: mirror, api: api, clock: clock, onProgress: onProgress)
    }

    /// Sends what is waiting, then reads what changed: the server answers a pull with this device's own
    /// changes already in it.
    public func sync() async throws {
        try await log.expireRejected()
        await log.drain()
        try await puller.pull()
    }

    /// Hex, so no id can name a file outside its folder.
    static func file(_ userId: String, in directory: URL) -> URL {
        directory.appending(path: Data(userId.utf8).map { String(format: "%02x", $0) }.joined() + ".sqlite")
    }

    public static func wipe(userId: String, in directory: URL) {
        let file = Self.file(userId, in: directory)
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: file.path + suffix))
        }
    }
}
