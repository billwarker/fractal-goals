import FractalDesign
import SwiftUI

/// The page behind every fractal screen, as App.css's `.content-container`: the app background ruled with a
/// `--color-grid` line every `--grid-unit` (index.css): 20 points, or 16 at phone widths (max-width 768px).
/// Every page takes it from here, so all of them rule the same grid.
struct GridPaper: View {
    /// The cell to rule, when the caller decides it (ExpandedChartFrame snaps its chart to this same cell).
    var cell: CGFloat? = nil
    @Environment(\.viewport) private var viewport

    nonisolated static let wide: CGFloat = 20 // web: client/src/index.css --grid-unit
    nonisolated static let phone: CGFloat = 16 // web: client/src/index.css --grid-unit (max-width: 768px)
    nonisolated static let phoneWidth: CGFloat = 768 // web: client/src/index.css @media (max-width: 768px)

    /// The grid's cell at this width (`--grid-unit`).
    static func cell(_ viewport: Viewport) -> CGFloat {
        viewport.atMost(phoneWidth) ? phone : wide
    }

    var body: some View {
        let spacing = cell ?? Self.cell(viewport)
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: 0, through: size.width, by: spacing) {
                lines.addRect(CGRect(x: x, y: 0, width: 1, height: size.height))
            }
            for y in stride(from: 0, through: size.height, by: spacing) {
                lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
            }
            context.fill(lines, with: .style(ThemeColor("color-grid")))
        }
        .background(Palette.appBackground)
        .ignoresSafeArea()
    }
}

extension View {
    /// Sets the screen on the web's ruled page.
    func gridPaper() -> some View { background(GridPaper()) }
}
