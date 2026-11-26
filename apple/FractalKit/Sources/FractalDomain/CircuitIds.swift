import CryptoKit
import Foundation

/// UUIDv5 ids a device derives for circuit structure, an activity's metrics and splits, and planned
/// sets, so it can name them before the server has seen them. Mirrors services/circuit_ids.py and
/// client/src/offline/circuitIds.js; all three are checked against tests/fixtures/circuit_id_vectors.json.
public enum CircuitIds {
    public static func uuidv5(namespace: String, name: String) -> String {
        guard let namespace = UUID(uuidString: namespace) else { preconditionFailure("Not a UUID: \(namespace)") }
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var bytes = Array(Insecure.SHA1.hash(data: data).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let at = { (from: Int, to: Int) in hex.dropFirst(from).prefix(to - from) }
        return "\(at(0, 8))-\(at(8, 12))-\(at(12, 16))-\(at(16, 20))-\(at(20, 32))"
    }

    public static func runSlotId(run: String, sourceSlot: String) -> String { uuidv5(namespace: run, name: "slot:\(sourceSlot)") }
    public static func runSlotInstanceId(run: String, sourceSlot: String) -> String {
        uuidv5(namespace: run, name: "slot-instance:\(sourceSlot)")
    }
    public static func initialRoundId(run: String, roundNumber: Int) -> String {
        uuidv5(namespace: run, name: "round:\(roundNumber)")
    }
    public static func roundMemberId(round: String, runSlot: String) -> String {
        uuidv5(namespace: round, name: "member:\(runSlot)")
    }
    public static func roundMemberSetId(round: String, runSlot: String) -> String {
        uuidv5(namespace: round, name: "set:\(runSlot)")
    }
    public static func roundMemberInstanceId(round: String, runSlot: String) -> String {
        uuidv5(namespace: round, name: "instance:\(runSlot)")
    }
    public static func activityMetricId(activity: String, index: Int) -> String {
        uuidv5(namespace: activity, name: "metric:\(index)")
    }
    public static func activitySplitId(activity: String, index: Int) -> String {
        uuidv5(namespace: activity, name: "split:\(index)")
    }
    public static func plannedSetId(instance: String, index: Int) -> String {
        uuidv5(namespace: instance, name: "planned-set:\(index)")
    }
}
