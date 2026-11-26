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

    public init(shape: String?, color: Color, secondaryColor: Color, isSmart: Bool, size: CGFloat) {
        self.shape = (shape ?? "circle").lowercased()
        self.color = color
        self.secondaryColor = secondaryColor
        self.isSmart = isSmart
        self.size = size
    }

    public var body: some View {
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 100, y: canvas.height / 100)
            if let illusion = GoalIllusions.shared.shapes[shape] {
                illusion.draw(in: context, color: color, secondary: secondaryColor, isSmart: isSmart)
            } else {
                BasicShape(name: shape).draw(in: context, color: color, secondary: secondaryColor, isSmart: isSmart)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
        var inside = context
        inside.clip(to: full)
        switch normalized {
        case "check":
            context.stroke(full, with: .color(color), style: round)
        case "circle":
            context.fill(full, with: .color(secondary))
            // A globe: latitudes and meridians, tilted 18° back.
            var globe = inside
            globe.concatenate(Self.rotation(-18))
            for (cy, rx, ry) in [(22.0, 30.0, 3.0), (41, 43, 5.5), (59, 43, 5.5), (78, 30, 3)] {
                globe.stroke(Path(ellipseIn: CGRect(x: 50 - rx, y: cy - ry, width: 2 * rx, height: 2 * ry)),
                             with: .color(color), lineWidth: 3.5)
            }
            for scale in [1.0, 0.58, -0.58, 0.18] {
                var meridian = globe
                meridian.concatenate(CGAffineTransform(translationX: 50, y: 50).scaledBy(x: scale, y: 1).translatedBy(x: -50, y: -50))
                meridian.stroke(Path(ellipseIn: CGRect(x: 6, y: 6, width: 88, height: 88)), with: .color(color), lineWidth: 4.5)
            }
            context.stroke(full, with: .color(color), lineWidth: 3)
        case "twelve-point-star":
            context.fill(full, with: .color(secondary))
            for (index, inset) in [20.0, 30, 40].enumerated() {
                let layer = index == 0 ? context : inside
                let side = 100 - 2 * inset
                for degrees in [0.0, 30, 60] {
                    let square = Path(CGRect(x: inset, y: inset, width: side, height: side)).applying(Self.rotation(degrees))
                    layer.fill(square, with: .color(secondary))
                    layer.stroke(square, with: .color(color), style: StrokeStyle(lineWidth: 5, lineJoin: .miter))
                }
            }
            context.fill(Path(ellipseIn: CGRect(x: 44, y: 44, width: 12, height: 12)), with: .color(secondary))
        case "triangle":
            context.fill(full, with: .color(color))
            inside.fill(SVGPath.parse("M50 165 L-40 5 L140 5 Z"), with: .color(secondary))
        case "square":
            context.fill(full, with: .color(color))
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
            context.fill(full, with: .color(color))
            let center = CGPoint(x: 50, y: 50)
            var ring = inside
            ring.concatenate(Self.scaled(0.62, around: center))
            ring.stroke(full, with: .color(secondary), lineWidth: 12)
            var core = inside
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
        }

        struct Animation: Sendable, Decodable {
            let attr: String
            let type: String?
            let values: [Value]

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

        func draw(in context: GraphicsContext, color: Color, secondary: Color, isSmart: Bool) {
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
                    children.forEach { draw($0, in: group) }
                    return
                }
                guard let d = node.first("d") ?? node.d else { return }
                let path = SVGPath.parse(d)
                var layer = context
                if let opacity = node.first("opacity").flatMap(Double.init) { layer.opacity = opacity }
                if let fill = tone(node.fill) { layer.fill(path, with: .color(fill), style: FillStyle(eoFill: true)) }
                if let stroke = tone(node.stroke), let width = node.sw {
                    // Dashes are written against `pathLength`; scale them to the path's real length.
                    let scale = node.pathLength.map { SVGPath.length(of: path) / $0 } ?? 1
                    let dash = (node.dash ?? "").split(whereSeparator: { $0 == " " || $0 == "," })
                        .compactMap { Double($0) }.map { CGFloat($0 * scale) }
                    let offset = (node.first("stroke-dashoffset").flatMap(Double.init) ?? 0) * scale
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
