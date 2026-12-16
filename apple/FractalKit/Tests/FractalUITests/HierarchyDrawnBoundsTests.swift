import FractalDesign
import SwiftUI
import Testing
@testable import FractalUI

/// HierarchyDrawnBounds measures the hierarchy's text with CoreText so the canvas can fit without drawing every node;
/// it must agree with what SwiftUI lays out, or the fit drifts from the web's.
@MainActor
@Suite("The hierarchy's measured text matches what SwiftUI draws")
struct HierarchyDrawnBoundsTests {
    /// The Text's size as SwiftUI lays it out, offered `width` as HierarchyNode's stack offers it.
    func laidOut(_ text: String, size: Double, bold: Bool, lineSpacing: Double, lines: Int, width: CGFloat) -> CGSize {
        let renderer = ImageRenderer(content: Text(text)
            .font(Metric.font(size: size, weight: bold ? .bold : .regular))
            .lineSpacing(lineSpacing)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        return renderer.cgImage.map { CGSize(width: CGFloat($0.width) / renderer.scale, height: CGFloat($0.height) / renderer.scale) } ?? .zero
    }

    @Test(arguments: ["Scales 4", "Work on arpeggios in every key, 12",
                      "Get sight reading clean and relaxed at a steady tempo before moving on (1203)"])
    func namesMeasureAsTheyDraw(_ name: String) throws {
        let width: CGFloat = 240
        let bounds = HierarchyDrawnBounds(nodeWidth: 270, mobile: true, dynamicTypeSize: .large)
        let measured = bounds.measureName(name, ultimate: false, width: width)
        let drawn = laidOut(name, size: HierarchyNode.nameSize(mobile: true, ultimate: false), bold: true,
                            lineSpacing: HierarchyNode.nameLineSpacing(mobile: true), lines: HierarchyNode.nameLines, width: width)
        #expect(abs(measured.width - drawn.width) <= 1.5, "\(name): measured \(measured), drawn \(drawn)")
        #expect(abs(measured.height - drawn.height) <= 1.5, "\(name): measured \(measured), drawn \(drawn)")
    }
}
