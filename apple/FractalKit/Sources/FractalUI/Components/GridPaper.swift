import FractalDesign
import SwiftUI

/// The page behind every fractal screen, as App.css's `.content-container`: the app background ruled
/// with a `--color-grid` line every 20 points.
struct GridPaper: View {
    /// 20 pt, or 16 where a page's phone layout sets `background-size: 16px 16px`.
    var spacing: CGFloat = 20

    var body: some View {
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
    func gridPaper(spacing: CGFloat = 20) -> some View { background(GridPaper(spacing: spacing)) }
}
