import CoreText
import FractalDesign
import FractalFeatures
import SwiftUI

/// What the hierarchy draws, worked out from the goals' text instead of drawing every node to measure it
/// (flowTreeViewport.js `getDrawnBounds`: each node's icon and text, and the connectors).
///
/// Drawing a 2,000-goal tree whole, only to fit it, took seconds; this measures each name and meta line with CoreText,
/// in the font, size, weight and Dynamic Type scale HierarchyNode draws them in, and lays them out as its stacks do.
/// So the canvas fits on its first frame and draws only the nodes near the screen from then on.
struct HierarchyDrawnBounds {
    let nodeWidth: CGFloat
    let mobile: Bool
    /// The fonts HierarchyNode draws in, made once: a font is costly to look up, and there's a name per goal.
    private let name: CTFont, ultimateName: CTFont, meta: CTFont, metaBold: CTFont, completed: CTFont

    private typealias Layout = GoalTree.HierarchyLayout
    private typealias Node = HierarchyNode

    init(nodeWidth: CGFloat, mobile: Bool, dynamicTypeSize: DynamicTypeSize) {
        self.nodeWidth = nodeWidth
        self.mobile = mobile
        func font(_ size: Double, bold: Bool) -> CTFont { Self.font(size, bold: bold, dynamicTypeSize: dynamicTypeSize) }
        name = font(Node.nameSize(mobile: mobile, ultimate: false), bold: true)
        ultimateName = font(Node.nameSize(mobile: mobile, ultimate: true), bold: true)
        meta = font(Node.metaSize, bold: false)
        metaBold = font(Node.metaSize, bold: true)
        completed = font(DesignTokens.shared.fontSize["xs"] ?? 12, bold: true)
    }

    func bounds(_ tree: GoalTree, displays: [String: GoalsModel.NodeDisplay], edges: CGRect) -> CGRect {
        let gap = Metric.spacing("sm"), inset = Metric.spacing("xs"), lineGap = Metric.spacing("2xs")
        let available = nodeWidth - Layout.iconSize - gap
        return tree.nodes.reduce(edges) { bounds, node in
            let at = Layout.position(node)
            let top = at.y + inset
            let icon = CGRect(x: at.x, y: top, width: Layout.iconSize, height: Layout.iconSize)
            let name = measureName(node.name, ultimate: node.type == "UltimateGoal", width: available)
            var line = CGSize.zero
            if let display = displays[node.id] {
                if let text = display.completed {
                    line = Self.measure(text, font: completed, width: available, lineSpacing: 0, lines: 1)
                } else {
                    var width: CGFloat = 0
                    if let age = display.age { width += Self.width(age, meta) }
                    if display.age != nil, display.due != nil { width += Self.width("|", meta) + Node.separatorPadding * 2 }
                    if let due = display.due { width += Self.width("Due: \(due.label)", metaBold) }
                    if let child = display.addChild { width += Node.metaGap + Self.width("+ Add \(child)", metaBold) }
                    line = CGSize(width: min(width, available), height: Self.lineHeight(meta))
                }
            }
            let text = CGRect(x: at.x + Layout.iconSize + gap, y: top, width: max(name.width, line.width),
                              height: name.height + lineGap + line.height)
            return bounds.union(icon).union(text)
        }
    }

    /// A goal's name as HierarchyNode draws it in `width`.
    func measureName(_ name: String, ultimate: Bool, width: CGFloat) -> CGSize {
        Self.measure(name, font: ultimate ? ultimateName : self.name, width: width,
                     lineSpacing: Node.nameLineSpacing(mobile: mobile), lines: Node.nameLines)
    }

    private static func font(_ size: Double, bold: Bool, dynamicTypeSize: DynamicTypeSize) -> CTFont {
        _ = Typeface.register
        let attributes: [CFString: Any] = [
            kCTFontFamilyNameAttribute: Typeface.family,
            // Font.Weight.bold, as Metric.font asks for it (the variable font draws its heaviest, 600).
            kCTFontTraitsAttribute: [kCTFontWeightTrait: bold ? 0.4 : 0.0],
        ]
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes as CFDictionary),
                                              Metric.scaledFontSize(size, for: dynamicTypeSize), nil)
    }

    static func lineHeight(_ font: CTFont) -> CGFloat {
        CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
    }

    static func width(_ text: String, _ font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// A Text's size with `lineLimit(lines)` in `width`: one line as wide as it runs, else wrapped by CoreText (as
    /// SwiftUI wraps), as wide as its widest line.
    static func measure(_ text: String, font: CTFont, width: CGFloat, lineSpacing: CGFloat, lines: Int) -> CGSize {
        let single = Self.width(text, font)
        let height = lineHeight(font)
        guard single > width, lines > 1 else { return CGSize(width: min(single, width), height: height) }
        let framesetter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0),
                                             CGPath(rect: CGRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude), transform: nil), nil)
        let all = (CTFrameGetLines(frame) as? [CTLine]) ?? []
        var drawn = Array(all.prefix(lines))
        // Text that runs past its last line ends that line with "…", the rest of the text truncated to fit.
        if all.count > lines, let last = drawn.last {
            let start = CTLineGetStringRange(last).location
            let rest = NSAttributedString(string: String(text.utf16.dropFirst(start)) ?? "", attributes: [.font: font])
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font]))
            if let truncated = CTLineCreateTruncatedLine(CTLineCreateWithAttributedString(rest), width, .end, ellipsis) {
                drawn[drawn.count - 1] = truncated
            }
        }
        // As SwiftUI sizes wrapped text: a broken line's width keeps the space it broke at.
        let widest = drawn.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }.max() ?? 0
        let count = CGFloat(drawn.count)
        return CGSize(width: min(widest, width), height: height * count + lineSpacing * max(0, count - 1))
    }
}
