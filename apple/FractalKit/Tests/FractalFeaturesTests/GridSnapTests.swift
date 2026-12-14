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

    @Test func fittedTicksFillTheHeightTheChartHas() throws {
        // 0–10 over 13 cells: steps of 2.5 fill 12 (steps of 2 would fill 10).
        let fitted = try #require(GridSnap.fittedTicks(0, 10, cells: 13))
        #expect(fitted.ticks == [0, 2.5, 5, 7.5, 10])
        #expect(fitted.cellsPerStep == 3)
        // Every step at least two cells, and the plot never taller than the cells it has.
        // Too short for three steps of two cells: no fit, and the chart keeps its own ticks.
        #expect(GridSnap.fittedTicks(48, 121, cells: 5) == nil)
        for cells in 6...30 {
            let row = try #require(GridSnap.fittedTicks(48, 121, cells: cells))
            #expect(row.cellsPerStep >= 2)
            #expect(row.cellsPerStep * (row.ticks.count - 1) <= cells)
            #expect(row.ticks.first! <= 48 && row.ticks.last! >= 121)
        }
    }
}
