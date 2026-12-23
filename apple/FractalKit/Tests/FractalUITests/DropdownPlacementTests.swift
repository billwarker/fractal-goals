import CoreGraphics
import Testing
@testable import FractalUI

/// FGDropdown's panel, placed as client/src/hooks/useAnchoredPortalPosition.js places the web's.
@Suite("Where a dropdown's panel goes")
struct DropdownPlacementTests {
    private func top(anchorY: CGFloat, height: CGFloat = 340, keyboardTop: CGFloat? = nil) -> CGFloat {
        dropdownTop(anchor: CGRect(x: 0, y: anchorY, width: 60, height: 26), height: height, screen: 844,
                    keyboardTop: keyboardTop, margin: 16, offset: 6)
    }

    @Test func underItsTriggerElseAbove() {
        #expect(top(anchorY: 200) == 232)
        #expect(top(anchorY: 600) == 254)
    }

    @Test func aFieldAtItsBottomClearsTheKeyboard() {
        // "Create a tag" at the foot of the tag picker, under a trigger low on the page.
        #expect(top(anchorY: 420, keyboardTop: 465) == 109) // ends at 449: 16 above the keyboard
        #expect(top(anchorY: 60, keyboardTop: 465) == 92)
    }

    @Test func aPanelTallerThanTheRoomKeepsItsTopOnScreen() {
        #expect(top(anchorY: 420, height: 460, keyboardTop: 465) == 16)
    }
}
