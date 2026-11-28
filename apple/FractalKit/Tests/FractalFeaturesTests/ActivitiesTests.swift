import FractalAPI
import Testing
@testable import FractalFeatures

@Suite("Manage Activities, as the web's catalogue, group order and builder")
struct ActivitiesTests {
    let groups: [JSONValue] = [
        ["id": "technique", "name": "Technique", "parent_id": .null, "sort_order": 0],
        ["id": "scales", "name": "Scales", "parent_id": "technique", "sort_order": 0],
        ["id": "repertoire", "name": "Repertoire", "parent_id": .null, "sort_order": 1],
        ["id": "empty", "name": "Empty", "parent_id": .null, "sort_order": 2],
    ]
    let activities: [JSONValue] = [
        ["id": "a", "name": "Major scales", "group_id": "scales"],
        ["id": "b", "name": "Blue Bossa", "group_id": "repertoire"],
        ["id": "c", "name": "Ear training", "group_id": .null],
    ]

    @Test func withoutSearchEveryGroupNestsAndCircuitsShowOnlyPopulatedBranches() {
        let all = ActivitiesModel.catalogue(items: activities, groups: groups, search: "", includeEmptyGroups: true)
        #expect(all.rootGroups.compactMap { $0["id"]?.string } == ["technique", "repertoire", "empty"])
        #expect(all.children(of: "technique").compactMap { $0["id"]?.string } == ["scales"])
        #expect(all.items(in: ActivitiesModel.Catalogue.ungrouped).compactMap { $0["id"]?.string } == ["c"])
        let circuits = ActivitiesModel.catalogue(items: [["id": "x", "name": "Warm-up", "group_id": "scales"]], groups: groups,
                                                 search: "", includeEmptyGroups: false)
        #expect(circuits.rootGroups.compactMap { $0["id"]?.string } == ["technique"])
    }

    @Test func searchKeepsAMatchingGroupsContentsAndAMatchingItemsAncestors() {
        let byItem = ActivitiesModel.catalogue(items: activities, groups: groups, search: "major", includeEmptyGroups: true)
        #expect(byItem.hasSearch)
        #expect(byItem.rootGroups.compactMap { $0["id"]?.string } == ["technique"])
        #expect(byItem.items(in: "scales").count == 1)
        #expect(byItem.resultCount == 1)
        let byGroup = ActivitiesModel.catalogue(items: activities, groups: groups, search: "techn", includeEmptyGroups: true)
        #expect(byGroup.children(of: "technique").compactMap { $0["id"]?.string } == ["scales"])
        #expect(byGroup.items(in: "scales").count == 1)
        #expect(byGroup.resultCount == 1)
    }

    @Test func aTopLevelGroupMovesWithItsDescendants() {
        #expect(ActivitiesModel.reorder(groups, moving: "repertoire", up: true) == ["repertoire", "technique", "scales", "empty"])
        #expect(ActivitiesModel.reorder(groups, moving: "technique", up: true) == nil)
        #expect(ActivitiesModel.reorder(groups, moving: "scales", up: false) == nil)
    }

    @Test func theBuilderSendsWhatBuildActivityPayloadSends() {
        var draft = ActivityDraft()
        draft.name = "Scales"
        draft.metrics = [.init(name: " Tempo ", unit: "bpm"), .init()]
        draft.hasSets = true
        #expect(draft.payload == [
            "name": "Scales", "description": "",
            "metrics": [["name": "Tempo", "unit": "bpm", "is_best_set_metric": false, "is_multiplicative": true, "track_progress": true]],
            "splits": [], "has_sets": true, "has_metrics": true, "has_splits": false, "group_id": .null, "goal_ids": [],
            "track_progress": true, "delta_display_mode": .null,
        ])
        draft.metrics = [.init(name: "Tempo", unit: "")]
        #expect(throws: ActivityDraft.DraftError(message: "Metric 1 must include both name and unit.")) { try draft.validMetrics().get() }
        draft.setHasMetrics(false)
        #expect(draft.payload["metrics"] == [] && draft.payload["track_progress"] == false)
    }

    @Test func aCopyDropsIdsAndAnEditNamesTheMetricsItRemoves() {
        let stored: JSONValue = ["id": "a", "name": "Scales", "has_sets": true, "has_metrics": true, "group_id": "scales",
                                 "metric_definitions": [["id": "m1", "name": "Tempo", "unit": "bpm"], ["id": "m2", "name": "Reps", "unit": "reps"]],
                                 "associated_goal_ids": ["g"]]
        let copy = ActivityDraft(stored, copy: true)
        #expect(copy.name == "Scales (Copy)" && copy.metrics.allSatisfy { $0.id == nil } && copy.goalIds == ["g"])
        var edit = ActivityDraft(stored)
        edit.metrics.removeLast()
        #expect(edit.removedMetrics(from: stored) == ["Reps"])
        edit.setBestSet(0, true)
        #expect(edit.metrics[0].isBestSet && edit.metrics[0].trackProgress)
    }
}
