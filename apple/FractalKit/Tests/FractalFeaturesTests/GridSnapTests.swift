import Testing
@testable import FractalFeatures

/// The cases client/src/components/analytics/__tests__/chartDensity.test.jsx checks pageGridSnap with.
@Suite("Expanded charts on the page grid, as pageGridSnap places them")
struct GridSnapTests {
    @Test func shiftsOntoTheNextGridLine() {
        #expect(GridSnap.gridShift(40, cell: 20) == 0)
        #expect(GridSnap.gridShift(53, cell: 20) == 7)
        #expect(GridSnap.gridShift(-3, cell: 20) == 3)
    }

    @Test func snapsEveryStepToWholeCellsWhenThatLosesLittleSpace() {
        #expect(GridSnap.snappedLength(1010, cell: 20, segments: 5) == 1000)
        #expect(GridSnap.snappedLength(860, cell: 20, segments: 7, unit: 40) == 840)
    }

    @Test func fillsInWholeCellsWhenSnappingEveryStepWouldShrinkTheChart() {
        #expect(GridSnap.snappedLength(1600, cell: 20, segments: 21) == 1600)
        #expect(GridSnap.snappedLength(310, cell: 20, segments: 40) == 300)
    }

    @Test func niceTicksCoverTheDataInRoundSteps() {
        #expect(GridSnap.niceTicks(48, 120, maxCount: 4) == [40, 60, 80, 100, 120])
        #expect(GridSnap.niceTicks(5, 8, maxCount: 4) == [5, 6, 7, 8])
        #expect(GridSnap.niceTicks(6, 6, maxCount: 4).count >= 2)
    }
}
