import FractalDesign
import SwiftUI

/// The up and down buttons that move an item in a list, the same everywhere. `move(-1)` moves it up and
/// `move(1)` down. `dimension` matches the icon buttons beside them in a dense row.
/// @web common/ReorderButtons
struct FGReorderButtons: View {
    let labels: (up: String, down: String)
    let isFirst: Bool
    let isLast: Bool
    var dimension: CGFloat = ReorderWeb.touchSize
    let move: (Int) -> Void

    var body: some View {
        arrow("↑", label: labels.up, disabled: isFirst, by: -1)
        arrow("↓", label: labels.down, disabled: isLast, by: 1)
    }

    private func arrow(_ glyph: String, label: String, disabled: Bool, by offset: Int) -> some View {
        Button { move(offset); Haptics.tick() } label: {
            // DM Sans has no arrows, so the browser draws them in the system font.
            Text(glyph).font(.system(size: ReorderWeb.arrow, weight: .medium))
        }
        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: dimension))
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}

enum ReorderWeb {
    static let touchSize: CGFloat = 36 // web: client/src/components/common/ReorderButtons.module.css .button (pointer: coarse)
    static let arrow: CGFloat = 12 // web: client/src/components/common/ReorderButtons.module.css .button (--font-size-xs)
}
