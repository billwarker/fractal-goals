import FractalDesign
import FractalFeatures
import SwiftUI

/// FlowTree.jsx's connectors under a pannable, zoomable goal canvas (HierarchyCanvas, TreeCanvas).
///
/// React Flow scales its whole SVG with the viewport, so lines, glows and dashes grow and shrink with the zoom
/// but stay vector-sharp. Scaling a drawn Canvas would blur them, so this draws in screen space instead: each
/// frame maps the cached layout segments through the camera, keeps those on screen, and strokes one path per
/// layer, at the zoomed width rounded to whole device pixels. Hierarchy lines, which only run across and down,
/// are centred on the pixel grid so they never straddle two rows; a line thinner than a pixel draws one pixel
/// wide at the coverage it would have had, as the browser's antialiasing shows it.
///
/// The still layers and the animated journey flow are separate canvases, so the flow's ticks redraw only the
/// dashes, never the glowing branches beneath them.
struct GoalEdgesCanvas: View {
    let edges: GoalEdges
    let camera: HierarchyCanvas.Camera
    let completedColor: Color
    /// Runs the journey flow (still previews and Reduce Motion hold it).
    var animatesFlow = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dark = scheme == .dark
        let renderer = Renderer(
            camera: camera,
            scale: max(displayScale, 1),
            axisAligned: edges.axisAligned,
            glowStrength: GoalEdges.glowStrength(dark: dark),
            inks: [
                .connection: ThemeColor("color-connection-line").color(dark: dark),
                .activeBranch: ThemeColor("color-active-branch-line").color(dark: dark),
                .completed: completedColor,
            ])
        ZStack(alignment: .topLeading) {
            Canvas { context, size in renderer.draw(edges.layers, in: &context, size: size) }
            if !edges.flow.isEmpty {
                TimelineView(.animation(minimumInterval: GoalEdges.flowFrameInterval, paused: reduceMotion || !animatesFlow)) { timeline in
                    let phase = reduceMotion ? 0 : Self.flowPhase(at: timeline.date)
                    Canvas { context, size in renderer.draw(edges.flow, in: &context, size: size, phase: phase) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// journeyFlowToRoot: the dash offset grows by one period (7 + 15 pt) every 1.25 s, so the dashes run from
    /// child to parent, towards the root.
    static func flowPhase(at date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: GoalEdges.flowPeriod) / GoalEdges.flowPeriod
    }

    /// How the active branch glows. `blur` is the web's `drop-shadow` as a Gaussian shadow filter, recomputed over
    /// the canvas each frame; `halo` stacks three wider, fainter strokes per shadow, which costs a stroke each.
    /// FRACTAL_EDGE_GLOW=halo picks the halo, to compare the two on a phone
    /// (planning/iphone-goals-tree-performance-2026-12-16.md).
    enum GlowStyle {
        case blur, halo

        static let current: GlowStyle = ProcessInfo.processInfo.environment["FRACTAL_EDGE_GLOW"] == "halo" ? .halo : .blur
    }

    struct Renderer {
        let camera: HierarchyCanvas.Camera
        let scale: CGFloat
        let axisAligned: Bool
        let glowStrength: Double
        let inks: [GoalEdges.Ink: Color]

        /// `phase` is the fraction of the dash period the flow has travelled.
        func draw(_ layers: [GoalEdges.Layer], in context: inout GraphicsContext, size: CGSize, phase: Double = 0) {
            let zoom = camera.zoom
            for layer in layers {
                let look = layer.look
                let pixels = look.width * zoom * scale
                let widthPixels = max(1, pixels.rounded())
                let width = widthPixels / scale
                // How far a stroke and its glow reach past the line, so segments just off screen still draw.
                let reach = width + (look.glows.map(\.radius).max() ?? 0) * zoom * 3
                let visible = CGRect(origin: .zero, size: size).insetBy(dx: -reach, dy: -reach)

                var path = Path()
                for segment in layer.segments {
                    var from = screen(segment.from), to = screen(segment.to)
                    if axisAligned {
                        from = snapped(from, widthPixels: widthPixels)
                        to = snapped(to, widthPixels: widthPixels)
                    }
                    let extent = CGRect(x: min(from.x, to.x), y: min(from.y, to.y),
                                        width: abs(to.x - from.x), height: abs(to.y - from.y)).insetBy(dx: -width, dy: -width)
                    guard extent.intersects(visible) else { continue }
                    path.move(to: from)
                    path.addLine(to: to)
                }
                guard !path.isEmpty else { continue }

                let color = inks[look.ink] ?? .clear
                var stroke = context
                stroke.opacity = look.opacity * min(1, pixels / widthPixels)
                let period = look.dash.reduce(0, +)
                func style(_ lineWidth: CGFloat) -> StrokeStyle {
                    StrokeStyle(lineWidth: lineWidth, lineCap: axisAligned ? .square : .round, lineJoin: axisAligned ? .miter : .round,
                                dash: look.dash.map { $0 * zoom }, dashPhase: phase * period * zoom)
                }
                if glowStrength > 0 {
                    for glow in look.glows {
                        switch GlowStyle.current {
                        case .blur:
                            stroke.addFilter(.shadow(color: color.opacity(glow.alpha * glowStrength), radius: glow.radius * zoom))
                        case .halo:
                            // Three bands out to the shadow's radius, a third of its alpha each: about the shadow's
                            // strength by the line, fading to a third at its edge.
                            for band in 1...3 {
                                stroke.stroke(path, with: .color(color.opacity(glow.alpha * glowStrength / 3)),
                                              style: style(width + glow.radius * zoom * CGFloat(band) * 2 / 3))
                            }
                        }
                    }
                }
                stroke.stroke(path, with: .color(color), style: style(width))
            }
        }

        private func screen(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * camera.zoom + camera.offset.x, y: point.y * camera.zoom + camera.offset.y)
        }

        /// A line an odd number of pixels wide is centred on a pixel's middle, an even one on a pixel edge, so
        /// it fills whole pixels. Every hierarchy coordinate is shared by a line across and a line down (a handle's
        /// height, an elbow's x), so snapping each the same way keeps the square-capped corners closed.
        private func snapped(_ point: CGPoint, widthPixels: CGFloat) -> CGPoint {
            let odd = Int(widthPixels) % 2 == 1
            func snap(_ value: CGFloat) -> CGFloat {
                odd ? ((value * scale).rounded(.down) + 0.5) / scale : (value * scale).rounded() / scale
            }
            return CGPoint(x: snap(point.x), y: snap(point.y))
        }
    }
}
