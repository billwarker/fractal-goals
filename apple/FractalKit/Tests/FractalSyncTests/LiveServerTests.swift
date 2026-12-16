import FractalAPI
import Foundation
import Synchronization
import Testing
@testable import FractalSync

/// The engine against the real API: `scripts/browser_test_server.py` running, and
/// `FRACTAL_TEST_SERVER=http://127.0.0.1:8012` set. Each device signs in as its own device, keeps its
/// own mirror and can be taken offline.
private let serverURL = ProcessInfo.processInfo.environment["FRACTAL_TEST_SERVER"].flatMap(URL.init(string:))

/// The network, with a switch, and seeded faults: answers lost after the server acted, and requests
/// delivered twice.
final class Gate: HTTPTransport {
    private let state = Mutex((online: true, faults: false, random: SeededRandom(seed: 0)))
    var isOnline: Bool { state.withLock { $0.online } }
    func set(online: Bool) { state.withLock { $0.online = online } }
    func faults(seed: UInt64) { state.withLock { $0 = (true, true, SeededRandom(seed: seed)) } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (online, roll) = state.withLock { state in (state.online, state.faults ? state.random.next() : 1) }
        guard online else { throw URLError(.notConnectedToInternet) }
        if roll < 0.15 { _ = try await URLSession.shared.send(request) }
        let answer = try await URLSession.shared.send(request)
        if roll < 0.35 { throw URLError(.networkConnectionLost) }
        return answer
    }
}

/// Pulls until `ready` holds: any transaction still open on the database server holds the feed back,
/// so a change can arrive late (never lost). Waits at most `seconds`.
func pullUntil(_ device: Device, seconds: Double = 60, _ ready: () throws -> Bool) async throws {
    let deadline = Date().addingTimeInterval(seconds)
    while true {
        try await device.sync.puller.pull()
        if try ready() || Date() > deadline { return }
        try await Task.sleep(for: .milliseconds(200))
    }
}

struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
}

struct Device {
    let online: Gate
    let auth: AuthSession
    let sync: AccountSync

    static func signIn(_ name: String) async throws -> Device {
        let gate = Gate()
        let api = APIClient(configuration: APIConfiguration(baseURL: serverURL!, build: 1, deviceName: name), transport: gate)
        let auth = AuthSession(api: api, store: MemoryCredentialStore())
        try await auth.signIn(identifier: "browser_user", password: "BrowserTest123!")
        guard case .signedIn(let userId) = await auth.state else {
            throw APIError(status: nil, message: "Not signed in", method: "POST", path: "auth/token")
        }
        let sync = try AccountSync(userId: userId, directory: nil, api: api.authenticated(by: auth),
                                   isOnline: { gate.isOnline })
        try await sync.puller.pull()
        return Device(online: gate, auth: auth, sync: sync)
    }

    /// Every record as this device shows it, keyed by type and id.
    func records() throws -> [String: JSONValue] {
        var all: [String: JSONValue] = [:]
        for type in ["goal", "session", "note", "activity", "template", "program"] {
            for entity in try sync.mirror.entities(type) { all["\(type):\(entity.id)"] = entity.data }
        }
        return all
    }
}

@Suite("Against the real server", .enabled(if: serverURL != nil), .serialized)
struct LiveServerTests {
    @Test func aFirstDownloadDecodesAsThePublishedContractSaysAndReplaysLikeTheServer() async throws {
        let phone = try await Device.signIn("Contract iPhone")
        let goals = try phone.sync.mirror.entities("goal")
        let sessions = try phone.sync.mirror.entities("session")
        #expect(!goals.isEmpty && !sessions.isEmpty)
        for goal in goals { _ = try goal.data.decode(as: Components.Schemas.Goal.self) }
        for session in sessions { _ = try session.data.decode(as: Components.Schemas.Session.self) }
        // A second device downloading now holds the same.
        let other = try await Device.signIn("Contract iPad")
        #expect(try other.records() == phone.records())
    }

    @Test func everySharedMergeCaseEndsAsTheServerSays() async throws {
        let shared = try fixture("sync_merge_cases.json") as! [String: Any]
        let start = shared["start"] as! [String: Any]
        let mac = try await Device.signIn("Merge Mac")
        let phone = try await Device.signIn("Merge iPhone")
        let rootId = try #require(try mac.sync.mirror.entities("goal").first { $0.data["attributes"]?["parent_id"]?.isNull ?? true }?.rootId)
        let base = Date().addingTimeInterval(-86_400)

        for entry in shared["cases"] as! [[String: Any]] {
            let name = entry["name"] as! String
            // A fresh goal, held by both devices as it began.
            let create = RecordOps.goalCreate(rootId: rootId, fields: [
                "name": .string(start["name"] as! String), "description": .string(start["description"] as! String),
                "type": "MidTermGoal", "parent_id": .string(rootId),
            ])
            try await mac.sync.log.submit(create)
            try await mac.sync.sync()
            let goalId = create.creates[0]
            try await pullUntil(phone) { try phone.sync.mirror.entity("goal", id: goalId)?.pending == false }
            let began = try #require(try phone.sync.mirror.entity("goal", id: goalId)?.data)

            for (index, edit) in (entry["edits"] as! [[String: Any]]).enumerated() {
                let device = index.isMultiple(of: 2) ? mac : phone
                let updates = (edit["set"] as! [String: Any]).mapValues { value -> JSONValue in
                    (value as? String).map(JSONValue.string) ?? .null
                }
                let at = ISO8601.format(base.addingTimeInterval(60 * (edit["at"] as! NSNumber).doubleValue))
                if let draft = RecordOps.goalUpdate(rootId: rootId, goal: began, updates: updates, editedAt: at) {
                    try await device.sync.log.submit(draft)
                    await device.sync.log.drain()
                }
            }
            let expected = (entry["result"] as! [String: Any]).mapValues { ($0 as? String).map(JSONValue.string) ?? .null }
            for device in [mac, phone] {
                try await pullUntil(device) {
                    let goal = try device.sync.mirror.entity("goal", id: goalId)
                    return goal?.pending == false && expected.allSatisfy { goal?.data[$0.key] == $0.value }
                }
                let goal = try #require(try device.sync.mirror.entity("goal", id: goalId))
                for (field, value) in expected {
                    #expect(goal.data[field] == value, "\(name): \(field)")
                }
                #expect(!goal.pending, "\(name)")
            }
            let conflicts = try await mac.sync.api.get("sync/conflicts", as: JSONValue.self)["conflicts"]?.array ?? []
            let lost = conflicts.filter { $0["entity_id"]?.string == goalId }.compactMap { $0["lost_value"]?.string ?? "" }
            #expect(lost.sorted() == (entry["lost"] as! [String]).sorted(), "\(name)")
        }
    }

    @Test func twoDevicesOfflineEndWithEverythingEitherMade() async throws {
        let mac = try await Device.signIn("Converge Mac")
        let phone = try await Device.signIn("Converge iPhone")
        let root = try #require(try mac.sync.mirror.entities("goal").first { $0.data["attributes"]?["parent_id"]?.isNull ?? true })
        let rootId = try #require(root.rootId)

        mac.online.set(online: false)
        phone.online.set(online: false)
        let goal = RecordOps.goalCreate(rootId: rootId, fields: ["name": "Made on the Mac", "type": "MidTermGoal",
                                                                  "parent_id": .string(rootId)])
        try await mac.sync.log.submit(goal)
        try await mac.sync.log.submit(RecordOps.noteCreate(rootId: rootId, fields: [
            "content": "About the new goal", "context_type": "goal", "context_id": .string(goal.creates[0]),
            "goal_id": .string(goal.creates[0]),
        ]))
        let note = RecordOps.noteCreate(rootId: rootId, fields: [
            "content": "Written on the phone", "context_type": "goal", "context_id": .string(root.id),
            "goal_id": .string(root.id),
        ])
        try await phone.sync.log.submit(note)
        // Shown at once, offline.
        #expect(try mac.sync.mirror.entity("goal", id: goal.creates[0])?.pending == true)
        #expect(try phone.sync.mirror.entity("note", id: note.creates[0])?.data["content"] == "Written on the phone")
        await mac.sync.log.drain()
        #expect(try await mac.sync.log.ops().allSatisfy { $0.state == .pending })

        mac.online.set(online: true)
        phone.online.set(online: true)
        try await mac.sync.sync()
        try await phone.sync.sync()
        try await mac.sync.puller.pull()

        let fresh = try await Device.signIn("Converge check")
        #expect(try mac.records() == fresh.records())
        #expect(try phone.records() == fresh.records())
        #expect(try fresh.records()["goal:\(goal.creates[0])"]?["name"] == "Made on the Mac")
        #expect(try fresh.records()["note:\(note.creates[0])"]?["content"] == "Written on the phone")
        #expect(try await mac.sync.log.ops().isEmpty)
        #expect(try await phone.sync.log.ops().isEmpty)
    }

    @Test(arguments: [1, 2, 3] as [UInt64])
    func lostAnswersAndRepeatedSendsNeitherLoseNorDoubleAChange(seed: UInt64) async throws {
        let phone = try await Device.signIn("Chaos iPhone \(seed)")
        let root = try #require(try phone.sync.mirror.entities("goal").first { $0.data["attributes"]?["parent_id"]?.isNull ?? true })
        let rootId = try #require(root.rootId)
        phone.online.faults(seed: seed)
        // Unique to this run: the server may hold an earlier run's notes.
        let prefix = "Chaos \(UUID().uuidString.prefix(8)) \(seed)-"
        var made: [String] = []
        for index in 0..<8 {
            let note = RecordOps.noteCreate(rootId: rootId, fields: [
                "content": .string("\(prefix)\(index)"), "context_type": "goal", "context_id": .string(root.id),
                "goal_id": .string(root.id),
            ])
            made.append(note.creates[0])
            try await phone.sync.log.submit(note)
        }
        for _ in 0..<40 where try await !phone.sync.log.ops().filter({ $0.state == .pending }).isEmpty {
            try await phone.sync.log.retryNow()
            await phone.sync.log.drain()
        }
        phone.online.set(online: true)
        let fresh = try await Device.signIn("Chaos check \(seed)")
        let notes = try fresh.sync.mirror.entities("note").filter { $0.data["content"]?.string?.hasPrefix(prefix) == true }
        #expect(Set(notes.map(\.id)) == Set(made))
        #expect(notes.count == made.count)
        #expect(try await phone.sync.log.ops().allSatisfy { $0.state == .acked })
    }

    @Test func signingOutEndsTheDevicesSession() async throws {
        let phone = try await Device.signIn("Sign-out iPhone")
        await phone.auth.signOut()
        #expect(await phone.auth.state == .signedOut)
        #expect(try await phone.auth.accessToken() == nil)
    }
}
