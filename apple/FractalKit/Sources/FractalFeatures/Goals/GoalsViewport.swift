import CoreGraphics
import Foundation

/// Which part of the goal tree's layout is worth drawing: what's on screen and one screen around it, in layout points.
///
/// The window is snapped outwards to tiles half a screen across (at the zoom rounded down to a half octave), so it
/// only changes once the view has panned that far or zoomed past a step. The node layers compare it, so most pan
/// and zoom frames leave every node alone. The web draws every node; this only leaves out ones too far off screen
/// to be seen, so nothing on screen differs.
public enum GoalsViewport {
    /// Below this zoom a node's 12pt name draws under 2.5pt, a grey smudge: the tree layout then draws only the
    /// goals' icons, in one canvas, instead of every node's views. The hierarchy never goes this far out (0.22) when
    /// fitting, and the showcase trees fit well above it.
    public static let detailZoom: Double = 0.2
    /// An icon drawn smaller than this (in points) is drawn as a dot of its colour: its shape can't be told apart.
    public static let iconDetailSize: Double = 6

    /// The window clipped to the layout's `extent`, or nil once it covers all of it: then everything is drawn, and
    /// panning about a tree that's wholly on screen never changes what the node layers are given.
    public static func window(zoom: Double, offset: CGPoint, size: CGSize, within extent: CGRect) -> CGRect? {
        let window = window(zoom: zoom, offset: offset, size: size)
        return window.contains(extent) ? nil : window.intersection(extent)
    }

    public static func window(zoom: Double, offset: CGPoint, size: CGSize) -> CGRect {
        guard zoom > 0, size.width > 0, size.height > 0 else { return .infinite }
        let step = pow(2, (log2(zoom) * 2).rounded(.down) / 2)
        let tile = max(size.width, size.height) / step / 2
        let around = CGRect(x: -offset.x / zoom, y: -offset.y / zoom, width: size.width / zoom, height: size.height / zoom)
            .insetBy(dx: -size.width / zoom, dy: -size.height / zoom)
        let minX = (around.minX / tile).rounded(.down) * tile, minY = (around.minY / tile).rounded(.down) * tile
        let maxX = (around.maxX / tile).rounded(.up) * tile, maxY = (around.maxY / tile).rounded(.up) * tile
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
