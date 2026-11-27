import FractalAPI
import Testing
@testable import FractalSync

@Suite("Effects of queued changes")
struct EffectTests {
    let session: JSONValue = [
        "id": "s", "name": "Practice",
        "activity_instances": [["id": "i1", "sets": [["id": "a", "reps": 5]]], ["id": "i2", "sets": []]],
    ]

    @Test func everyEditCanBeAppliedTwice() {
        let effect = Effect(type: "session", id: "s", rootId: "r", edits: [
            .set([.key("name")], "Evening"),
            .upsert([.key("activity_instances"), .id("i1"), .key("sets")], ["id": "b", "reps": 3]),
            .upsert([.key("activity_instances"), .id("i1"), .key("sets")], ["id": "a", "reps": 8]),
            .remove([.key("activity_instances"), .id("i2")]),
        ])
        let once = effect.apply(to: session)
        #expect(effect.apply(to: once) == once)
        #expect(once?["name"] == "Evening")
        #expect(once?["activity_instances"] == [["id": "i1", "sets": [["id": "a", "reps": 8], ["id": "b", "reps": 3]]]])
    }

    @Test func editsToSomethingRemovedElsewhereChangeNothing() {
        let effect = Effect(type: "session", id: "s", rootId: "r", edits: [
            .set([.key("activity_instances"), .id("gone"), .key("notes")], "x"),
        ])
        #expect(effect.apply(to: session) == session)
        #expect(effect.apply(to: nil) == nil)
    }

    @Test func createsAndDeletes() {
        let create = Effect(type: "note", id: "n", rootId: "r", edits: [.replace(["id": "n", "content": "Hi"])])
        #expect(create.apply(to: nil) == ["id": "n", "content": "Hi"])
        #expect(Effect(type: "note", id: "n", rootId: "r", edits: [.delete]).apply(to: create.apply(to: nil)) == nil)
        let nested = Effect(type: "goal", id: "g", rootId: "r", edits: [.set([.key("attributes"), .key("parent_id")], "p")])
        #expect(nested.apply(to: ["id": "g"])?["attributes"]?["parent_id"] == "p")
    }
}

@Suite("Effects that reach every copy of a session's instance")
struct SessionEffectTests {
    /// The feed's session shape: an instance in activity_instances, in each section's exercises and items,
    /// and a circuit run only inside an item.
    static let session: JSONValue = [
        "id": "s",
        "activity_instances": [["id": "i", "tags": []]],
        "attributes": ["session_data": ["sections": [
            ["name": "A", "exercises": [["instance_id": "i", "tags": []]],
             "items": [["type": "activity", "activity_instance_id": "i", "activity": ["instance_id": "i", "tags": []]],
                       ["type": "circuit", "circuit_run_id": "r", "circuit": ["id": "r", "rounds": []]]]],
            ["name": "B", "items": []],
        ]]],
    ]

    @Test func matchAndAllReachEveryCopy() {
        let tags: JSONValue = [["id": "t"]]
        let sections: [PathStep] = [.key("attributes"), .key("session_data"), .key("sections"), .all]
        let effect = Effect(type: "session", id: "s", rootId: "root", edits: [
            .set([.key("activity_instances"), .id("i"), .key("tags")], tags),
            .set(sections + [.key("exercises"), .match("instance_id", "i"), .key("tags")], tags),
            .set(sections + [.key("items"), .match("activity_instance_id", "i"), .key("activity"), .key("tags")], tags),
        ])
        let result = effect.apply(to: Self.session)!
        let first = result["attributes"]?["session_data"]?["sections"]?.array?[0]
        #expect(result["activity_instances"]?.array?[0]["tags"] == tags)
        #expect(first?["exercises"]?.array?[0]["tags"] == tags)
        #expect(first?["items"]?.array?[0]["activity"]?["tags"] == tags)
        #expect(result["attributes"]?["session_data"]?["sections"]?.array?[1]["items"] == .array([]))
    }

    @Test func upsertByInsertsAtAPositionOnceAndReplacesAfter() {
        let items: [PathStep] = [.key("attributes"), .key("session_data"), .key("sections"), .index(0), .key("items")]
        let item: JSONValue = ["type": "activity", "activity_instance_id": "new"]
        let add = Effect(type: "session", id: "s", rootId: nil, edits: [.upsertBy(items, key: "activity_instance_id", value: item, index: 0)])
        let once = add.apply(to: Self.session)!
        let twice = add.apply(to: once)!
        #expect(once == twice)
        #expect(once["attributes"]?["session_data"]?["sections"]?.array?[0]["items"]?.array?.first == item)
        #expect(once["attributes"]?["session_data"]?["sections"]?.array?[1]["items"] == .array([]))
        let removal = Effect(type: "session", id: "s", rootId: nil, edits: [.remove(items + [.match("circuit_run_id", "r")])])
        #expect(removal.apply(to: Self.session)!["attributes"]?["session_data"]?["sections"]?.array?[0]["items"]?.array?.count == 1)
    }
}
