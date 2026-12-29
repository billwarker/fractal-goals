import CoreGraphics
import Testing
@testable import FractalUI

/// FGDropdown's panel, placed as client/src/hooks/useAnchoredPortalPosition.js places the web's.
@Suite("Where a dropdown's panel goes")
struct DropdownPlacementTests {
    private func top(anchorY: CGFloat, height: CGFloat = 340, keyboardTop: CGFloat? = nil) -> CGFloat {
        dropdownTop(anchor: CGRect(x: 0, y: anchorY, width: 60, height: 26), height: height, safeBottom: 844,
                    keyboardTop: keyboardTop, margin: 16, offset: 6)
    }

    @Test func underItsTriggerElseAbove() {
        #expect(top(anchorY: 200) == 232)
        #expect(top(anchorY: 600) == 254)
    }

    @Test func roomOnNeitherSideKeepsItOnScreenClearOfTheHomeIndicator() {
        // A calendar from a date field mid-form on an iPhone 13 mini.
        let y = dropdownTop(anchor: CGRect(x: 40, y: 413, width: 319, height: 38), height: 340, safeTop: 50, safeBottom: 778,
                            keyboardTop: nil, margin: 8, offset: 6)
        #expect(y == 67) // above: under the status bar
        let tall = dropdownTop(anchor: CGRect(x: 40, y: 380, width: 319, height: 38), height: 380, safeTop: 50, safeBottom: 778,
                               keyboardTop: nil, margin: 8, offset: 6)
        #expect(tall == 390) // neither side: ends 8 above the home indicator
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
