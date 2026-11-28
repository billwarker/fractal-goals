import FractalAPI
import Testing
@testable import FractalFeatures

/// client/src/utils/tagPickerOptions.js toggleTagSelection.
@Suite("Choosing tags, as the web's tag picker does")
struct SessionTagTests {
    let families: [JSONValue] = [["id": "mood", "single_select": true], ["id": "gear", "single_select": false]]
    let catalog: [JSONValue] = [["id": "calm", "family_id": "mood"], ["id": "tired", "family_id": "mood"],
                                ["id": "metronome", "family_id": "gear"], ["id": "amp", "family_id": "gear"]]

    @Test func aSingleSelectFamilyKeepsOneTag() {
        let next = SessionDetailModel.toggle(["calm", "amp"], tag: catalog[1], families: families, catalog: catalog)
        #expect(next == ["amp", "tired"])
    }

    @Test func otherFamiliesAddAndRemove() {
        #expect(SessionDetailModel.toggle(["amp"], tag: catalog[2], families: families, catalog: catalog) == ["amp", "metronome"])
        #expect(SessionDetailModel.toggle(["amp", "metronome"], tag: catalog[3], families: families, catalog: catalog) == ["metronome"])
    }
}
