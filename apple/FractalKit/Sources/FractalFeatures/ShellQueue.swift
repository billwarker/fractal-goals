import Foundation
import Synchronization

/// The embedded web app's unsent changes: one file per change, per account, as the Mac app keeps them
/// (desktop/src/queue.rs). Each call returns only once the disk holds the change, because the page then
/// tells the person it is saved.
public final class ShellQueue: Sendable {
    let directory: URL
    private let lock = Mutex(())

    public init(directory: URL) { self.directory = directory }

    // Hex, so no id can name a file outside its folder.
    private func account(_ userId: String) -> URL { directory.appending(path: Self.hex(userId)) }
    private func file(_ userId: String, _ opId: String) -> URL { account(userId).appending(path: "\(Self.hex(opId)).json") }
    static func hex(_ value: String) -> String { Data(value.utf8).map { String(format: "%02x", $0) }.joined() }

    public func all(_ userId: String) throws -> [String] {
        try lock.withLock { _ in
            let folder = account(userId)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
            var changes: [String] = []
            for name in names.sorted() where name.hasSuffix(".json") {
                let path = folder.appending(path: name)
                let data = try Data(contentsOf: path)
                if let text = String(data: data, encoding: .utf8), (try? JSONSerialization.jsonObject(with: data)) != nil {
                    changes.append(text)
                } else {
                    // Kept for support, but one damaged file mustn't hide every other change.
                    try FileManager.default.moveItem(at: path, to: path.deletingPathExtension().appendingPathExtension("unreadable"))
                }
            }
            return changes
        }
    }

    public func put(_ userId: String, _ opId: String, _ value: String) throws {
        try lock.withLock { _ in
            try FileManager.default.createDirectory(at: account(userId), withIntermediateDirectories: true)
            // Written beside and moved over, so a crash leaves the old change or the new one.
            try Data(value.utf8).write(to: file(userId, opId), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    public func delete(_ userId: String, _ opId: String) throws {
        try lock.withLock { _ in
            do {
                try FileManager.default.removeItem(at: file(userId, opId))
            } catch CocoaError.fileNoSuchFile {}
        }
    }

    public func clear(_ userId: String) throws {
        try lock.withLock { _ in
            do {
                try FileManager.default.removeItem(at: account(userId))
            } catch CocoaError.fileNoSuchFile {}
        }
    }
}
