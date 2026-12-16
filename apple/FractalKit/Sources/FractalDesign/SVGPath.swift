import Foundation
import SwiftUI

/// SVG path data (`d`) as a SwiftUI Path, so the app draws the web's icon geometry exactly.
/// Handles every command: M L H V C S Q T A Z, absolute and relative.
public enum SVGPath {
    public static func parse(_ data: String) -> Path {
        var path = Path()
        var tokens = Tokens(data)
        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastControl: CGPoint?
        var command: Character = "M"
        while let next = tokens.command(orRepeat: command) {
            command = next
            let relative = command.isLowercase
            let origin = relative ? current : .zero
            let point = { () -> CGPoint? in
                guard let x = tokens.number(), let y = tokens.number() else { return nil }
                return CGPoint(x: origin.x + x, y: origin.y + y)
            }
            switch command.uppercased().first! {
            case "M":
                guard let target = point() else { return path }
                path.move(to: target)
                current = target
                start = target
                // Further pairs after a move are lines.
                command = relative ? "l" : "L"
                lastControl = nil
            case "L":
                guard let target = point() else { return path }
                path.addLine(to: target)
                current = target
                lastControl = nil
            case "H":
                guard let x = tokens.number() else { return path }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
                lastControl = nil
            case "V":
                guard let y = tokens.number() else { return path }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
                lastControl = nil
            case "C":
                guard let first = point(), let second = point(), let target = point() else { return path }
                path.addCurve(to: target, control1: first, control2: second)
                lastControl = second
                current = target
            case "S":
                let first = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                guard let second = point(), let target = point() else { return path }
                path.addCurve(to: target, control1: first, control2: second)
                lastControl = second
                current = target
            case "Q":
                guard let control = point(), let target = point() else { return path }
                path.addQuadCurve(to: target, control: control)
                lastControl = control
                current = target
            case "T":
                let control = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                guard let target = point() else { return path }
                path.addQuadCurve(to: target, control: control)
                lastControl = control
                current = target
            case "A":
                guard let rx = tokens.number(), let ry = tokens.number(), let rotation = tokens.number(),
                      let large = tokens.flag(), let sweep = tokens.flag(), let target = point() else { return path }
                addArc(&path, from: current, to: target, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep)
                current = target
                lastControl = nil
            case "Z":
                path.closeSubpath()
                current = start
                lastControl = nil
            default:
                return path
            }
        }
        return path
    }

    /// An elliptical arc in SVG's endpoint form, as cubic curves (SVG 1.1, appendix F.6).
    static func addArc(_ path: inout Path, from p0: CGPoint, to p1: CGPoint, rx: Double, ry: Double, rotation: Double,
                       large: Bool, sweep: Bool) {
        guard p0 != p1 else { return }
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0 else {
            path.addLine(to: p1)
            return
        }
        let phi = rotation * .pi / 180
        let (cosPhi, sinPhi) = (cos(phi), sin(phi))
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy, y1 = -sinPhi * dx + cosPhi * dy
        let scale = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if scale > 1 {
            rx *= sqrt(scale)
            ry *= sqrt(scale)
        }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = sqrt(max(0, numerator / denominator))
        if large == sweep { factor = -factor }
        let cx1 = factor * rx * y1 / ry, cy1 = -factor * ry * x1 / rx
        let center = CGPoint(x: cosPhi * cx1 - sinPhi * cy1 + (p0.x + p1.x) / 2,
                             y: sinPhi * cx1 + cosPhi * cy1 + (p0.y + p1.y) / 2)
        let angle = { (ux: Double, uy: Double, vx: Double, vy: Double) -> Double in
            let sign: Double = ux * vy - uy * vx < 0 ? -1 : 1
            let dot = (ux * vx + uy * vy) / (hypot(ux, uy) * hypot(vx, vy))
            return sign * acos(min(1, max(-1, dot)))
        }
        let theta = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }
        let segments = Int(ceil(abs(delta) / (.pi / 2)))
        let step = delta / Double(segments)
        let handle = 4.0 / 3.0 * tan(step / 4)
        let pointAt = { (t: Double) -> CGPoint in
            let (u, v): (Double, Double) = (rx * cos(t), ry * sin(t))
            return CGPoint(x: center.x + u * cosPhi - v * sinPhi, y: center.y + u * sinPhi + v * cosPhi)
        }
        let tangentAt = { (t: Double) -> CGPoint in
            let (u, v): (Double, Double) = (-rx * sin(t), ry * cos(t))
            return CGPoint(x: u * cosPhi - v * sinPhi, y: u * sinPhi + v * cosPhi)
        }
        for index in 0..<segments {
            let a = theta + Double(index) * step, b = a + step
            let start = pointAt(a), end = pointAt(b), ta = tangentAt(a), tb = tangentAt(b)
            path.addCurve(to: end, control1: CGPoint(x: start.x + handle * ta.x, y: start.y + handle * ta.y),
                          control2: CGPoint(x: end.x - handle * tb.x, y: end.y - handle * tb.y))
        }
    }

    /// The length of a path, for dashes written against `pathLength`. Curves are measured as 16 chords.
    public static func length(of path: Path) -> Double {
        var total = 0.0, current = CGPoint.zero, start = CGPoint.zero
        let distance = { (a: CGPoint, b: CGPoint) in hypot(b.x - a.x, b.y - a.y) }
        path.forEach { element in
            switch element {
            case .move(let to):
                current = to
                start = to
            case .line(let to):
                total += distance(current, to)
                current = to
            case .quadCurve(let to, let control):
                let from = current
                total += chords(16) { t in quadratic(from, control, to, t) }
                current = to
            case .curve(let to, let c1, let c2):
                let from = current
                total += chords(16) { t in cubic(from, c1, c2, to, t) }
                current = to
            case .closeSubpath:
                total += distance(current, start)
                current = start
            }
        }
        return total
    }

    static func quadratic(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        let a = u * u, b = 2 * u * t, d = t * t
        return CGPoint(x: a * p0.x + b * c.x + d * p1.x, y: a * p0.y + b * c.y + d * p1.y)
    }

    static func cubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        let x: Double = a * p0.x + b * c1.x + c * c2.x + d * p1.x
        let y: Double = a * p0.y + b * c1.y + c * c2.y + d * p1.y
        return CGPoint(x: x, y: y)
    }

    private static func chords(_ count: Int, _ point: (Double) -> CGPoint) -> Double {
        var total = 0.0, previous = point(0)
        for index in 1...count {
            let next = point(Double(index) / Double(count))
            total += hypot(next.x - previous.x, next.y - previous.y)
            previous = next
        }
        return total
    }

    struct Tokens {
        private let characters: [Character]
        private var index = 0

        init(_ text: String) { characters = Array(text) }

        private mutating func skipSeparators() {
            while index < characters.count, characters[index].isWhitespace || characters[index] == "," { index += 1 }
        }

        /// The next command letter, or (when numbers follow) the previous one repeated.
        mutating func command(orRepeat previous: Character) -> Character? {
            skipSeparators()
            guard index < characters.count else { return nil }
            if characters[index].isLetter {
                defer { index += 1 }
                return characters[index]
            }
            return previous.uppercased() == "Z" ? nil : previous
        }

        mutating func number() -> Double? {
            skipSeparators()
            let begin = index
            if index < characters.count, "+-".contains(characters[index]) { index += 1 }
            var sawDot = false, sawExponent = false
            while index < characters.count {
                let character = characters[index]
                if character.isNumber {
                    index += 1
                } else if character == ".", !sawDot, !sawExponent {
                    sawDot = true
                    index += 1
                } else if "eE".contains(character), !sawExponent, index > begin {
                    sawExponent = true
                    index += 1
                    if index < characters.count, "+-".contains(characters[index]) { index += 1 }
                } else {
                    break
                }
            }
            return Double(String(characters[begin..<index]))
        }

        /// An arc flag: one digit, which SVG allows with no separator after it.
        mutating func flag() -> Bool? {
            skipSeparators()
            guard index < characters.count, characters[index] == "0" || characters[index] == "1" else { return nil }
            defer { index += 1 }
            return characters[index] == "1"
        }
    }
}
