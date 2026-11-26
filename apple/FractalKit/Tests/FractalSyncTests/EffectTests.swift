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
