import Testing
@testable import FractalFeatures

/// The heatmap summary's time on activities, as GoalActivityHeatmap.jsx's timeSpent writes it.
@Suite("A goal's time on activities")
struct GoalTimeSpentTests {
    @Test func readsAsTheWebWritesIt() {
        #expect(GoalTimelineModel.timeSpent(0) == "")
        #expect(GoalTimelineModel.timeSpent(59) == "")
        #expect(GoalTimelineModel.timeSpent(60) == " · 1m on activities")
        #expect(GoalTimelineModel.timeSpent(3600) == " · 1h on activities")
        #expect(GoalTimelineModel.timeSpent(12_000) == " · 3h 20m on activities")
    }
}
