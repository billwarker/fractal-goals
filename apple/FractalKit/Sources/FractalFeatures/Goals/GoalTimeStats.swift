import CoreGraphics
import FractalAPI
import Foundation

/// components/flowTree/flowTreeTimeStats.js: the FlowTree's time split (each child's share of its siblings'
/// activity time, from GET …/goals/time-stats) and the edge details' wording, which flowTreeGraphUtils.js puts on
/// each edge (`timeShare`). Checked against tests/fixtures/flow_tree_time_stats_cases.json.
public enum GoalTimeStats {
    public struct Stat: Sendable, Equatable {
        public let seconds: Double
        public let lastActivityAt: String?

        public init(seconds: Double, lastActivityAt: String?) {
            self.seconds = seconds
            self.lastActivityAt = lastActivityAt
        }
    }

    public struct Share: Sendable, Equatable {
        /// Nil when none of the siblings has time.
        public let share: Double?
        public let seconds: Double
        public let lastActivityAt: String?
        public let siblingCount: Int
    }

    public struct Lines: Sendable, Equatable {
        public let title: String
        public let time: String
        public let share: String
        public let last: String
    }

    /// The `goals` of a time-stats answer.
    public static func stats(from answer: JSONValue) -> [String: Stat] {
        (answer["goals"]?.object ?? [:]).mapValues { goal in
            Stat(seconds: goal["seconds"]?.number ?? 0, lastActivityAt: goal["last_activity_at"]?.string)
        }
    }

    /// siblingShares: edge id (`parent-child`) → the child's share of its siblings' summed time, over every
    /// child so filters don't move the ratios.
    public static func siblingShares(_ childrenByParent: [String: [String]], _ stats: [String: Stat]) -> [String: Share] {
        var result: [String: Share] = [:]
        for (parentId, childIds) in childrenByParent {
            let seconds = childIds.map { stats[$0]?.seconds ?? 0 }
            let total = seconds.reduce(0, +)
            for (index, childId) in childIds.enumerated() {
                result["\(parentId)-\(childId)"] = Share(share: total > 0 ? seconds[index] / total : nil, seconds: seconds[index],
                                                         lastActivityAt: stats[childId]?.lastActivityAt, siblingCount: childIds.count)
            }
        }
        return result
    }

    /// showsShareLabel: an only child's share is always 100%, and a branch with no time has none.
    public static func showsShareLabel(_ share: Share?) -> Bool {
        guard let share, share.share != nil else { return false }
        return share.siblingCount > 1
    }

    /// formatShare: "38%", "<1%", "0%", or "—".
    public static func formatShare(_ share: Double?) -> String {
        guard let share else { return "—" }
        if share > 0 && share < 0.005 { return "<1%" }
        return "\(Int((share * 100).rounded()))%"
    }

    /// formatActivityDuration: "2h 14m", "45m", "30s", "0m".
    public static func formatActivityDuration(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.rounded()))
        if whole == 0 { return "0m" }
        if whole < 60 { return "\(whole)s" }
        let hours = whole / 3600, minutes = (whole % 3600) / 60
        if hours == 0 { return "\(minutes)m" }
        return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
    }

    static func date(_ iso: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }

    /// formatLastActivity: "today", "yesterday", "3 days ago", "2 weeks ago", "4 months ago", "1 year ago", "never".
    public static func formatLastActivity(_ iso: String?, now: Date = Date()) -> String {
        guard let iso, let at = date(iso) else { return "never" }
        let days = Int((max(0, now.timeIntervalSince(at)) / 86_400).rounded(.down))
        switch days {
        case 0: return "today"
        case 1: return "yesterday"
        case ..<14: return "\(days) days ago"
        case ..<60: return "\(days / 7) weeks ago"
        case ..<365: return "\(days / 30) months ago"
        default:
            let years = days / 365
            return "\(years) \(years == 1 ? "year" : "years") ago"
        }
    }

    /// edgeStatsLines: the edge details, as the web's tooltip and tap card word them.
    public static func lines(childName: String, parentName: String, seconds: Double, share: Double?, lastActivityAt: String?,
                             windowDays: Int?, now: Date = Date()) -> Lines {
        let period = windowDays.map { "in the last \($0) days" } ?? "all time"
        return Lines(
            title: childName,
            time: "\(formatActivityDuration(seconds)) of activity \(period)",
            share: share == nil ? "No activity under \(parentName) \(period)" : "\(formatShare(share)) of \(parentName)'s branch",
            last: lastActivityAt != nil ? "Last activity \(formatLastActivity(lastActivityAt, now: now))" : "No activity yet")
    }
}

extension GoalTree {
    /// Where an edge's share point goes. GoalEdges merges a hierarchy parent's trunk into one line to draw it,
    /// so each edge's own junction with the trunk is worked out here.
    public struct EdgeHit: Sendable, Equatable {
        public let id: String
        public let parentId: String
        public let childId: String
        /// Where its share point sits, in layout points: the middle of a tree line, or in the hierarchy the
        /// junction where the child's branch leaves the parent's trunk (`atJunction`).
        public let label: CGPoint
        public let atJunction: Bool
        /// A tree line running down to the left: its number goes on the left, clear of the line.
        public let numberOnLeft: Bool
    }

    public func edgeHits(_ geometry: EdgeGeometry) -> [EdgeHit] {
        let byId = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var childrenOf: [String: [Node]] = [:]
        for edge in edges { if let child = byId[edge.childId] { childrenOf[edge.parentId, default: []].append(child) } }
        return edges.compactMap { edge -> EdgeHit? in
            guard let parent = byId[edge.parentId], let child = byId[edge.childId] else { return nil }
            let id = "\(edge.parentId)-\(edge.childId)"
            switch geometry {
            case .hierarchy:
                let from = HierarchyLayout.handle(parent)
                let handle = HierarchyLayout.handle(child)
                let to = CGPoint(x: handle.x, y: handle.y)
                let siblings = (childrenOf[edge.parentId] ?? []).map(HierarchyLayout.handle)
                let elbow = siblings.reduce(from.x) { min($0, $1.x) } - HierarchyLayout.stepOffset
                return EdgeHit(id: id, parentId: edge.parentId, childId: edge.childId,
                               label: CGPoint(x: elbow, y: to.y), atJunction: true, numberOnLeft: false)
            case .tree(let positions, let iconSize):
                guard let a = positions[edge.parentId], let b = positions[edge.childId] else { return nil }
                let from = CGPoint(x: a.x + iconSize / 2, y: a.y + iconSize / 2)
                let to = CGPoint(x: b.x + iconSize / 2, y: b.y + iconSize / 2)
                return EdgeHit(id: id, parentId: edge.parentId, childId: edge.childId,
                               label: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2), atJunction: false,
                               numberOnLeft: to.x < from.x)
            }
        }
    }
}
