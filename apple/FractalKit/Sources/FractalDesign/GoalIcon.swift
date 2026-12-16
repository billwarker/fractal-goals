import Foundation
import SwiftUI

/// A goal's icon, as components/atoms/GoalIcon.jsx draws it: the level's shape, filled for an ordinary
/// goal, and the detailed SMART version (rings, globe, layered squares) for a SMART one. Drawn in the
/// web's 100×100 space, so every shape matches it point for point. The impossible figures come from
/// GoalIcons.json, exported from the web's own geometry.
public struct GoalIcon: View {
    let shape: String
    let color: Color
    let secondaryColor: Color
    let isSmart: Bool
    let size: CGFloat
    let animated: Bool
    /// AnimatedGoalIcon's `reduced`: the slower timings (the selection screen's logo).
    let reduced: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(shape: String?, color: Color, secondaryColor: Color, isSmart: Bool, size: CGFloat, animated: Bool = false,
                reduced: Bool = false) {
        self.shape = (shape ?? "circle").lowercased()
        self.color = color
        self.secondaryColor = secondaryColor
        self.isSmart = isSmart
        self.size = size
        self.animated = animated
        self.reduced = reduced
    }

    public var body: some View {
        let shouldAnimate = animated && isSmart && !reduceMotion
        if shouldAnimate {
            TimelineView(.animation) { timeline in
                canvas(time: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            canvas(time: nil)
        }
    }

    private func canvas(time: TimeInterval?) -> some View {
        Canvas { context, canvas in
            Self.draw(shape: shape, in: context, rect: CGRect(origin: .zero, size: canvas), color: color,
                      secondaryColor: secondaryColor, isSmart: isSmart, time: time, reduced: reduced)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The icon drawn into `rect` of another canvas: GoalIcon's own drawing, for a layer that draws many at once
    /// (the goal tree zoomed far out). `time` animates a SMART icon; nil draws it still.
    public static func draw(shape: String, in context: GraphicsContext, rect: CGRect, color: Color, secondaryColor: Color,
                            isSmart: Bool, time: TimeInterval? = nil, reduced: Bool = false) {
        var context = context
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 100, y: rect.height / 100)
        if let illusion = GoalIllusions.shared.shapes[shape] {
            illusion.draw(in: context, color: color, secondary: secondaryColor, isSmart: isSmart, time: time)
        } else {
            let basic = BasicShape(name: shape)
            if let time, isSmart {
                basic.drawAnimated(in: context, color: color, secondary: secondaryColor, time: time, reduced: reduced)
            } else {
                basic.draw(in: context, color: color, secondary: secondaryColor, isSmart: isSmart)
            }
        }
    }
}

/// The level shapes drawn from primitives, as GoalIcon.jsx's `getPath`.
struct BasicShape {
    let name: String

    var normalized: String {
        switch name {
        case "square", "triangle", "diamond", "hexagon", "star", "check": name
        case "twelvepointstar", "twelve-point-star": "twelve-point-star"
        default: "circle"
        }
    }

    /// The full silhouette.
    var full: Path {
        switch normalized {
        case "square": Path(CGRect(x: 5, y: 5, width: 90, height: 90))
        case "triangle": SVGPath.parse("M50 5 L95 85 L5 85 Z")
        case "diamond": SVGPath.parse("M50 5 L95 50 L50 95 L5 50 Z")
        case "hexagon": SVGPath.parse("M50 5 L93.3 30 L93.3 70 L50 95 L6.7 70 L6.7 30 Z")
        case "star": SVGPath.parse("M50 5 L64.5 35 L97 40 L73.5 63 L79 95 L50 80 L21 95 L26.5 63 L3 40 L35.5 35 Z")
        case "check": SVGPath.parse("M20 50 L40 70 L80 30")
        case "twelve-point-star": Self.rotatedSquares(inset: 20)
        default: Path(ellipseIn: CGRect(x: 6, y: 6, width: 88, height: 88))
        }
    }

    static func rotatedSquares(inset: Double) -> Path {
        var path = Path()
        let side = 100 - 2 * inset
        for degrees in [0.0, 30, 60] {
            path.addPath(Path(CGRect(x: inset, y: inset, width: side, height: side)), transform: rotation(degrees))
        }
        return path
    }

    static func rotation(_ degrees: Double, around center: CGPoint = CGPoint(x: 50, y: 50)) -> CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).rotated(by: degrees * .pi / 180)
            .translatedBy(x: -center.x, y: -center.y)
    }

    static func scaled(_ factor: Double, around center: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: factor, y: factor)
            .translatedBy(x: -center.x, y: -center.y)
    }

    func draw(in context: GraphicsContext, color: Color, secondary: Color, isSmart: Bool) {
        let full = self.full
        let check = normalized == "check"
        let round = StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round)
        guard isSmart else {
            if check { context.stroke(full, with: .color(color), style: round) } else { context.fill(full, with: .color(color)) }
            return
        }
        let animatedContext = context
        var inside = animatedContext
        inside.clip(to: full)
        switch normalized {
        case "check":
            animatedContext.stroke(full, with: .color(color), style: round)
        case "circle":
            animatedContext.fill(full, with: .color(secondary))
            // A globe: latitudes and meridians, tilted 18° back.
            var globe = inside
            globe.concatenate(Self.rotation(-18))
            for (cy, rx, ry) in [(22.0, 30.0, 3.0), (41, 43, 5.5), (59, 43, 5.5), (78, 30, 3)] {
                globe.stroke(Path(ellipseIn: CGRect(x: 50 - rx, y: cy - ry, width: 2 * rx, height: 2 * ry)),
                             with: .color(color), lineWidth: 3.5)
            }
            for baseScale in [1.0, 0.58, -0.58, 0.18] {
                var meridian = globe
                meridian.concatenate(CGAffineTransform(translationX: 50, y: 50).scaledBy(x: baseScale, y: 1).translatedBy(x: -50, y: -50))
                meridian.stroke(Path(ellipseIn: CGRect(x: 6, y: 6, width: 88, height: 88)), with: .color(color), lineWidth: 4.5)
            }
            animatedContext.stroke(full, with: .color(color), lineWidth: 3)
        case "twelve-point-star":
            animatedContext.fill(full, with: .color(secondary))
            for (index, inset) in [20.0, 30, 40].enumerated() {
                let layer = index == 0 ? animatedContext : inside
                let side = 100 - 2 * inset
                for degrees in [0.0, 30, 60] {
                    let square = Path(CGRect(x: inset, y: inset, width: side, height: side)).applying(Self.rotation(degrees))
                    layer.fill(square, with: .color(secondary))
                    layer.stroke(square, with: .color(color), style: StrokeStyle(lineWidth: 5, lineJoin: .miter))
                }
            }
            animatedContext.fill(Path(ellipseIn: CGRect(x: 44, y: 44, width: 12, height: 12)), with: .color(secondary))
        case "triangle":
            animatedContext.fill(full, with: .color(color))
            inside.fill(SVGPath.parse("M50 165 L-40 5 L140 5 Z"), with: .color(secondary))
        case "square":
            animatedContext.fill(full, with: .color(color))
            let layers: [(size: Double, degrees: Double, fill: Color?, stroke: Color)] = [
                (90, 0, nil, color), (56, 45, secondary, color), (24, 0, color, color), (10, 45, secondary, secondary),
            ]
            for layer in layers {
                let inset = (100 - layer.size) / 2
                let square = Path(CGRect(x: inset, y: inset, width: layer.size, height: layer.size))
                    .applying(Self.rotation(layer.degrees))
                if let fill = layer.fill { inside.fill(square, with: .color(fill)) }
                inside.stroke(square, with: .color(layer.stroke), lineWidth: 5)
            }
        default:
            // Diamond, hexagon and star: a ring cut into the shape, and a small core.
            animatedContext.fill(full, with: .color(color))
            let center = CGPoint(x: 50, y: 50)
            var ring = inside
            ring.concatenate(Self.scaled(0.62, around: center))
            ring.stroke(full, with: .color(secondary), lineWidth: 12)
            var core = inside
            core.concatenate(Self.scaled(0.18, around: center))
            core.fill(full, with: .color(color))
            animatedContext.stroke(full, with: .color(color), lineWidth: 4)
        }
    }
}

/// AnimatedGoalIcon.jsx for the level shapes: a SMART goal's detailing brought to life, at the web's keyframes and
/// timings (`reduced` is its slower set). `time` is seconds on any steady clock; each loop runs from its start.
extension BasicShape {
    /// The keyframe value at `progress` (0…1) through piecewise-linear stops.
    static func keyframe(_ stops: [(Double, Double)], _ progress: Double) -> Double {
        guard let first = stops.first else { return 0 }
        if progress <= first.0 { return first.1 }
        for (a, b) in zip(stops, stops.dropFirst()) where progress <= b.0 {
            return a.1 + (b.1 - a.1) * (progress - a.0) / max(b.0 - a.0, .ulpOfOne)
        }
        return stops.last!.1
    }

    /// How far through a loop of `period` seconds, after a CSS `delay` (negative: already under way).
    static func progress(_ time: TimeInterval, period: Double, delay: Double = 0) -> Double {
        let elapsed = (time - delay).truncatingRemainder(dividingBy: period)
        return (elapsed < 0 ? elapsed + period : elapsed) / period
    }

    func drawAnimated(in context: GraphicsContext, color: Color, secondary: Color, time: TimeInterval, reduced: Bool) {
        let full = self.full
        let center = CGPoint(x: 50, y: 50)
        var masked = context
        masked.clip(to: full)
        switch normalized {
        case "check":
            context.stroke(full, with: .color(color), style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
        case "circle":
            // The globe: latitudes still, four meridians turning (scaleX 1 → 0 → −1 → 0 → 1), tilted 18° back.
            context.fill(full, with: .color(secondary))
            var globe = masked
            globe.concatenate(Self.rotation(-18))
            for (cy, rx, ry) in [(22.0, 30.0, 3.0), (41, 43, 5.5), (59, 43, 5.5), (78, 30, 3)] {
                globe.stroke(Path(ellipseIn: CGRect(x: 50 - rx, y: cy - ry, width: 2 * rx, height: 2 * ry)), with: .color(color), lineWidth: 3.5)
            }
            let period = reduced ? 20.0 : 14
            for index in 0..<4 {
                let progress = Self.progress(time, period: period, delay: -Double(index) / 4 * period)
                let scaleX = Self.keyframe([(0, 1), (0.25, 0), (0.5, -1), (0.75, 0), (1, 1)], progress)
                var meridian = globe
                meridian.concatenate(CGAffineTransform(translationX: 50, y: 50).scaledBy(x: scaleX, y: 1).translatedBy(x: -50, y: -50))
                meridian.stroke(Path(ellipseIn: CGRect(x: 6, y: 6, width: 88, height: 88)), with: .color(color), lineWidth: 4.5)
            }
            context.stroke(full, with: .color(color), lineWidth: 3)
        case "twelve-point-star":
            // Three layers of three squares (60, 40, 20), turning: the outer two clockwise, the inner one back.
            context.fill(full, with: .color(secondary))
            let period = reduced ? 7.0 : 4.8
            let turn = Self.progress(time, period: period) * 360
            for (layerIndex, side) in [60.0, 40, 20].enumerated() {
                let clockwise = (layerIndex / 2) % 2 == 0
                let layer = layerIndex == 0 ? context : masked
                let inset = (100 - side) / 2
                for base in [0.0, 30, 60] {
                    let square = Path(CGRect(x: inset, y: inset, width: side, height: side))
                        .applying(Self.rotation(base + (clockwise ? turn : -turn)))
                    layer.fill(square, with: .color(secondary))
                    layer.stroke(square, with: .color(color), style: StrokeStyle(lineWidth: 5, lineJoin: .miter))
                }
            }
            context.fill(Path(ellipseIn: CGRect(x: 44, y: 44, width: 12, height: 12)), with: .color(secondary))
        case "triangle":
            // An inverted triangle grows from the centroid to cover the shape, then the colours swap and it grows again.
            let period = reduced ? 6.0 : 4
            let cycle = Int((time / period).rounded(.down))
            let flipped = cycle % 2 == 1
            let scale = max(0.001, Self.progress(time, period: period))
            context.fill(full, with: .color(flipped ? secondary : color))
            masked.fill(SVGPath.parse("M50 165 L-40 5 L140 5 Z").applying(Self.scaled(scale, around: CGPoint(x: 50, y: 175.0 / 3))),
                        with: .color(flipped ? color : secondary))
        case "square":
            // The fractal sequence: one square at a time, 15 growing ×1.45 over seven steps (45° every other), in the
            // secondary colour over the primary, held, then the same in the primary over the secondary.
            let interval = reduced ? 1.4 : 1.0
            let hold = reduced ? 1.6 : 1.2
            let steps = 7
            let phaseLength = interval * Double(steps) + hold
            let elapsed = Self.progress(time, period: phaseLength * 2) * phaseLength * 2
            let phase = elapsed < phaseLength ? 0 : 1
            let step = min(steps - 1, Int((elapsed - Double(phase) * phaseLength) / interval))
            context.fill(full, with: .color(phase == 0 ? color : secondary))
            let side = 15 * pow(1.45, Double(step))
            let square = Path(CGRect(x: 50 - side / 2, y: 50 - side / 2, width: side, height: side))
                .applying(Self.rotation(step % 2 == 0 ? 45 : 0))
            masked.fill(square, with: .color(phase == 0 ? secondary : color))
        default:
            // Diamond, hexagon and star: three rings of the secondary colour rippling out from the core, then the core
            // and the edge in the primary.
            context.fill(full, with: .color(color))
            let period = reduced ? 3.5 : 2.5
            for index in 0..<3 {
                let progress = Self.progress(time, period: period, delay: -Double(index) / 3 * period)
                let scale = Self.keyframe([(0, 0.01), (1, 1.1)], progress)
                let width = Self.keyframe([(0, 1), (0.1, 5), (0.85, 16), (1, 20)], progress)
                let opacity = Self.keyframe([(0, 0), (0.1, 1), (0.85, 1), (1, 0)], progress)
                var ring = masked
                ring.opacity = opacity
                ring.concatenate(Self.scaled(scale, around: center))
                ring.stroke(full, with: .color(secondary), lineWidth: width)
            }
            var core = context
            core.concatenate(Self.scaled(0.18, around: center))
            core.fill(full, with: .color(color))
            context.stroke(full, with: .color(color), lineWidth: 4)
        }
    }
}

/// The impossible figures, as illusionShapes.js describes them, at their first (static) frame.
public struct GoalIllusions: Sendable {
    public static let shared: GoalIllusions = {
        guard let url = Bundle.module.url(forResource: "GoalIcons", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            preconditionFailure("GoalIcons.json is missing or malformed: run npm run export:tokens in client/")
        }
        return GoalIllusions(shapes: file.illusions)
    }()

    public let shapes: [String: Illusion]

    /// The shapes in the order the level editor offers them.
    public var names: [String] { shapes.keys.sorted() }

    struct File: Decodable { let illusions: [String: Illusion] }

    public struct Illusion: Sendable, Decodable {
        public let label: String
        let silhouette: [Silhouette]
        let nodes: [Node]
        let clips: [String: String]?

        enum Silhouette: Sendable, Decodable {
            case fill(String)
            case stroke(String, width: Double)

            init(from decoder: any Decoder) throws {
                if let d = try? decoder.singleValueContainer().decode(String.self) {
                    self = .fill(d)
                } else {
                    let keyed = try decoder.container(keyedBy: CodingKeys.self)
                    self = .stroke(try keyed.decode(String.self, forKey: .d), width: try keyed.decode(Double.self, forKey: .sw))
                }
            }

            enum CodingKeys: String, CodingKey { case d, sw }
        }

        struct Node: Sendable, Decodable {
            let d: String?
            let fill: String?
            let stroke: String?
            let sw: Double?
            let join: String?
            let cap: String?
            let dash: String?
            let pathLength: Double?
            let anims: [Animation]?
            let g: [Node]?
            let clip: String?

            /// The first value of an animated attribute: the static icon rests there.
            func first(_ attribute: String) -> String? {
                anims?.first { $0.attr == attribute && $0.type == nil }?.values.first.flatMap(\.text)
            }

            /// The value of an animated attribute at `time` (or its static rest value when `time == nil`).
            func value(for attribute: String, at time: TimeInterval?) -> String? {
                guard let anim = anims?.first(where: { $0.attr == attribute && $0.type == nil }),
                      !anim.values.isEmpty else { return nil }
                guard let time, let dur = anim.dur, dur > 0, anim.values.count > 1 else {
                    return anim.values.first?.text
                }
                let progress = time.truncatingRemainder(dividingBy: dur) / dur
                if anim.calcMode == "discrete" {
                    return anim.values[anim.frameIndex(for: progress)].text
                }
                // A path blends between its keyframes as SVG's linear `<animate attributeName="d">` does, when they
                // share their commands (cube star's faces turning); otherwise it steps.
                if attribute == "d" {
                    return anim.interpolatedPath(for: progress) ?? anim.values[anim.frameIndex(for: progress)].text
                }
                if let number = anim.interpolatedNumber(for: progress) {
                    return String(number)
                }
                return anim.values[anim.frameIndex(for: progress)].text
            }

            func rotationTransform(at time: TimeInterval?) -> CGAffineTransform? {
                guard let time,
                      let anim = anims?.first(where: { $0.attr == "transform" && $0.type == "rotate" }),
                      let dur = anim.dur, dur > 0, anim.values.count >= 2,
                      let start = anim.values.first?.text, let end = anim.values.last?.text else { return nil }
                let sParts = start.split(separator: " ").compactMap { Double($0) }
                let eParts = end.split(separator: " ").compactMap { Double($0) }
                guard let sAngle = sParts.first, let eAngle = eParts.first else { return nil }
                let cx = sParts.count >= 3 ? sParts[1] : 50
                let cy = sParts.count >= 3 ? sParts[2] : 50
                let progress = time.truncatingRemainder(dividingBy: dur) / dur
                let angle = sAngle + (eAngle - sAngle) * progress
                return BasicShape.rotation(angle, around: CGPoint(x: cx, y: cy))
            }
        }

        struct Animation: Sendable, Decodable {
            let attr: String
            let type: String?
            let values: [Value]
            let dur: Double?
            let keyTimes: [Double]?
            let calcMode: String?

            func frameIndex(for progress: Double) -> Int {
                guard !values.isEmpty else { return 0 }
                if let keyTimes, keyTimes.count == values.count {
                    var chosen = 0
                    for (idx, kt) in keyTimes.enumerated() where progress >= kt { chosen = idx }
                    return chosen
                }
                return min(values.count - 1, max(0, Int(floor(progress * Double(values.count)))))
            }

            func interpolatedNumber(for progress: Double) -> Double? {
                let nums = values.compactMap { value -> Double? in
                    switch value {
                    case .number(let n): n
                    case .text(let s): Double(s)
                    }
                }
                guard nums.count == values.count, nums.count >= 2 else { return nil }
                let scaled = progress * Double(nums.count - 1)
                let idx = min(nums.count - 2, max(0, Int(floor(scaled))))
                let frac = scaled - Double(idx)
                return nums[idx] + (nums[idx + 1] - nums[idx]) * frac
            }

            /// Between the two path keyframes either side of `progress` (evenly spaced, as `values` alone are), each
            /// number interpolated; nil when the two don't share their commands.
            func interpolatedPath(for progress: Double) -> String? {
                let paths = values.compactMap(\.text)
                guard paths.count == values.count, paths.count >= 2 else { return nil }
                let scaled = progress * Double(paths.count - 1)
                let index = min(paths.count - 2, max(0, Int(floor(scaled))))
                let fraction = scaled - Double(index)
                let (fromParts, fromNumbers) = Self.split(paths[index])
                let (toParts, toNumbers) = Self.split(paths[index + 1])
                guard fromParts == toParts, fromNumbers.count == toNumbers.count else { return nil }
                var result = ""
                for (offset, part) in fromParts.enumerated() {
                    result += part
                    if offset < fromNumbers.count {
                        let value = fromNumbers[offset] + (toNumbers[offset] - fromNumbers[offset]) * fraction
                        result += String(format: "%.3f", value)
                    }
                }
                return result
            }

            /// A path's text around its numbers (one more than the numbers), and the numbers.
            static func split(_ path: String) -> ([String], [Double]) {
                var parts = [""]
                var numbers: [Double] = []
                var current = ""
                for character in path {
                    if character.isNumber || character == "." || (character == "-" && current.isEmpty) {
                        current.append(character)
                    } else {
                        if !current.isEmpty, let number = Double(current) { numbers.append(number); parts.append(""); current = "" }
                        parts[parts.count - 1].append(character)
                    }
                }
                if !current.isEmpty, let number = Double(current) { numbers.append(number); parts.append("") }
                return (parts, numbers)
            }

            enum Value: Sendable, Decodable {
                case text(String)
                case number(Double)

                init(from decoder: any Decoder) throws {
                    let container = try decoder.singleValueContainer()
                    if let number = try? container.decode(Double.self) { self = .number(number) } else {
                        self = .text(try container.decode(String.self))
                    }
                }

                var text: String? {
                    switch self {
                    case .text(let value): value
                    case .number(let value): String(value)
                    }
                }
            }
        }

        func draw(in context: GraphicsContext, color: Color, secondary: Color, isSmart: Bool, time: TimeInterval? = nil) {
            guard isSmart else {
                for entry in silhouette {
                    switch entry {
                    case .fill(let d):
                        let path = SVGPath.parse(d)
                        context.fill(path, with: .color(color), style: FillStyle(eoFill: true))
                        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    case .stroke(let d, let width):
                        context.stroke(SVGPath.parse(d), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .butt))
                    }
                }
                return
            }
            let tone = { (token: String?) -> Color? in
                switch token {
                case nil, "none": nil
                case "p": color
                case "s": secondary
                case let other?: Self.color(other)
                }
            }
            func draw(_ node: Node, in context: GraphicsContext) {
                if let children = node.g {
                    var group = context
                    if let clip = node.clip, let d = clips?[clip] {
                        group.clip(to: SVGPath.parse(d), style: FillStyle(eoFill: true))
                    }
                    if let transform = node.rotationTransform(at: time) {
                        group.concatenate(transform)
                    }
                    children.forEach { draw($0, in: group) }
                    return
                }
                guard let d = node.value(for: "d", at: time) ?? node.d else { return }
                let path = SVGPath.parse(d)
                var layer = context
                if let transform = node.rotationTransform(at: time) { layer.concatenate(transform) }
                if let opacity = node.value(for: "opacity", at: time).flatMap(Double.init) { layer.opacity = opacity }
                if let fill = tone(node.fill) { layer.fill(path, with: .color(fill), style: FillStyle(eoFill: true)) }
                if let stroke = tone(node.stroke), let width = node.sw {
                    // Dashes are written against `pathLength`; scale them to the path's real length.
                    let scale = node.pathLength.map { SVGPath.length(of: path) / $0 } ?? 1
                    let dash = (node.dash ?? "").split(whereSeparator: { $0 == " " || $0 == "," })
                        .compactMap { Double($0) }.map { CGFloat($0 * scale) }
                    let offset = (node.value(for: "stroke-dashoffset", at: time).flatMap(Double.init) ?? 0) * scale
                    layer.stroke(path, with: .color(stroke), style: StrokeStyle(
                        lineWidth: width, lineCap: Self.cap(node.cap), lineJoin: Self.join(node.join ?? "round"),
                        dash: dash, dashPhase: CGFloat(offset)))
                }
            }
            nodes.forEach { draw($0, in: context) }
        }

        static func cap(_ value: String?) -> CGLineCap {
            switch value {
            case "round": .round
            case "square": .square
            default: .butt
            }
        }

        static func join(_ value: String) -> CGLineJoin {
            switch value {
            case "miter": .miter
            case "bevel": .bevel
            default: .round
            }
        }

        /// A literal colour in the data ("#rrggbb").
        static func color(_ value: String) -> Color? {
            guard value.hasPrefix("#"), value.count == 7, let rgb = UInt32(value.dropFirst(), radix: 16) else { return nil }
            return Color(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                         blue: Double(rgb & 0xFF) / 255)
        }
    }
}
