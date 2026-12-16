import FractalAPI
import QuartzCore
import SwiftUI

/// How smoothly the goal tree pans and zooms, for the speed tests (PerformanceTests' goals-gestures phase,
/// planning/iphone-goals-tree-performance-2026-12-16.md). Only while FRACTAL_PERF_LOG is set and a gesture is under
/// way, a display link times each frame; when the gesture ends it logs one line:
/// `{"name":"frames","detail":"goals.tree.pinch","ms":<95th percentile frame ms>,"note":"hitches=3 frames=120 icons=14"}`.
/// A hitch is a frame that took more than one and a half display periods. `icons` is how many animated goal icons
/// were on screen, which culling should keep to what's visible.
@MainActor
final class FrameMonitor {
    static let shared = FrameMonitor()

    #if os(iOS)
    private var link: CADisplayLink?
    #endif
    private var label = ""
    private var zoomed = false
    private var previous: CFTimeInterval = 0
    private var period: CFTimeInterval = 0
    private var frames: [CFTimeInterval] = []
    /// Animated goal icons on screen now (GoalIcon's animation, counted where the tree mounts it).
    private(set) var animatedIcons = 0

    func begin(_ label: String) {
        #if os(iOS)
        guard Perf.logging, link == nil else { return }
        self.label = label
        zoomed = false
        previous = 0
        frames.removeAll(keepingCapacity: true)
        let link = CADisplayLink(target: Tick(self), selector: #selector(Tick.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        #endif
    }

    /// The gesture zoomed (a pinch), not only panned.
    func noteZoom() { zoomed = true }

    func end() {
        #if os(iOS)
        guard let link else { return }
        link.invalidate()
        self.link = nil
        #endif
        guard frames.count > 1, period > 0 else { return }
        let sorted = frames.sorted()
        let p95 = sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.down)))]
        let hitches = frames.filter { $0 > period * 1.5 }.count
        Perf.log("frames", "\(label).\(zoomed ? "pinch" : "pan")", ms: p95 * 1000,
                 note: "hitches=\(hitches) frames=\(frames.count) icons=\(animatedIcons)")
    }

    func iconAppeared() { animatedIcons += 1 }
    func iconDisappeared() { animatedIcons = max(0, animatedIcons - 1) }

    #if os(iOS)
    fileprivate func tick(_ link: CADisplayLink) {
        period = link.targetTimestamp - link.timestamp
        if previous > 0 { frames.append(link.timestamp - previous) }
        previous = link.timestamp
    }

    /// CADisplayLink holds its target strongly; this holds the monitor weakly. The link runs on the main run loop.
    @MainActor private final class Tick: NSObject {
        weak var monitor: FrameMonitor?
        init(_ monitor: FrameMonitor) { self.monitor = monitor }
        @objc func tick(_ link: CADisplayLink) { monitor?.tick(link) }
    }
    #endif
}

extension View {
    /// Counts an animated goal icon while it's mounted, for FrameMonitor's `icons` (only under the speed tests).
    @ViewBuilder func countedAnimatedIcon(_ animates: Bool) -> some View {
        if animates && Perf.logging {
            onAppear { FrameMonitor.shared.iconAppeared() }
                .onDisappear { FrameMonitor.shared.iconDisappeared() }
        } else {
            self
        }
    }
}
