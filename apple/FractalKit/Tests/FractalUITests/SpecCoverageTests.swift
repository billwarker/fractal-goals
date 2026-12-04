import FractalDesign
import SwiftUI
import Testing
@testable import FractalUI

/// Every specimen a primitive can ask for exists: a missing one stops a Debug build and, before the fallback,
/// crashed the app (an add-activity modal's `button.chip.xs`, 2026-12-04). `.fg` combinations the web doesn't
/// measure are caught in the sources by apple/scripts/check-native-reuse.mjs.
@Suite("The primitives' specimens are all measured")
struct SpecCoverageTests {
    private func missing(_ ids: [String]) -> [String] { ids.filter { ComponentSpecs.all[$0] == nil } }

    @Test func everyCaseOfEachPrimitiveHasItsSpecimen() {
        var ids: [String] = []
        ids += FGBadge.Variant.allCases.flatMap { variant in FGBadge.Size.allCases.map { "badge.\(variant.rawValue).\($0.rawValue)" } }
        ids += FGToggleTabs<String>.Size.allCases.map { "toggleTabs.\($0.rawValue)" }
        ids += FGIconButtonStyle.Variant.allCases.flatMap { variant in FGIconButtonStyle.Size.allCases.map { "iconButton.\(variant.rawValue).\($0.rawValue)" } }
        ids += FGHeaderButtonStyle.Variant.allCases.map { "headerButton.\($0.rawValue)" }
        ids += FGSpinner.Size.allCases.map { "spinner.\($0.rawValue)" }
        ids += FGLoadingState.Variant.allCases.map { "loadingState.\($0.rawValue)" }
        ids += FGCard<EmptyViewStandIn>.Padding.allCases.map { "card.\($0.rawValue)" }
        ids += FGText.Size.allCases.map { "text.\($0.rawValue)" }
        ids += FGText.Tone.allCases.filter { $0 != .primary }.map { "text.md.\($0.rawValue)" }
        ids += FGText.Weight.allCases.filter { $0 != .normal }.map { "text.md.\($0.rawValue)" }
        ids += (1...6).map { "heading.h\($0)" }
        ids += FGModalFooter<EmptyViewStandIn>.Alignment.allCases.map { "modalFooter.\($0.rawValue)" }
        ids += TemplateNameBadge.Size.allCases.map { "templateNameBadge.\($0.rawValue)" }
        ids += FGModalPresentation.allCases.map { "modal.\($0.rawValue)" }
        #expect(missing(ids) == [])
    }
}

typealias EmptyViewStandIn = SwiftUI.EmptyView
