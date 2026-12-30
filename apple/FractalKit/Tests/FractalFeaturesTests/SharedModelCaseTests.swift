import CoreGraphics
import FractalAPI
import Foundation
import Testing
@testable import FractalFeatures

/// The ports checked against cases the web's own helpers wrote (client/scripts/export-shared-model-cases.mjs).
@Suite("Shared cases: plans, goal condition series, timeline entries, program duplication")
struct SharedModelCaseTests {
    static func load(_ name: String) -> JSONValue {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized
        let data = try! Data(contentsOf: root.appending(path: "tests/fixtures/\(name)"))
        return try! JSONDecoder().decode(JSONValue.self, from: data)
    }

    static func optional(_ value: JSONValue?) -> JSONValue? {
        guard let value, !value.isNull else { return Optional<JSONValue>.none }
        return value
    }

    /// services/effective_goal_activities.py over tests/fixtures/effective_goal_activities_cases.json (the server
    /// and client/src/utils/effectiveGoalActivities.js check the same cases).
    @Test func effectiveGoalsMatchTheServer() {
        let cases = Self.load("effective_goal_activities_cases.json")["cases"]?.array ?? []
        #expect(!cases.isEmpty)
        for testCase in cases {
            let byId = { (rows: [JSONValue]) in
                Dictionary(rows.compactMap { row in row["id"]?.string.map { ($0, row) } }, uniquingKeysWith: { a, _ in a })
            }
            let links = GoalActivityLinks(goals: byId(testCase["goals"]?.array ?? []),
                                          activities: byId(testCase["activities"]?.array ?? []),
                                          groups: testCase["groups"]?.array ?? [])
            for (activityId, expected) in testCase["expected"]?.object ?? [:] {
                #expect(links.effectiveGoals(ofActivity: activityId).sorted() == (expected.array ?? []).compactMap(\.string),
                        "\(testCase["name"]?.string ?? ""): \(activityId)")
            }
        }
    }

    /// client/src/utils/billingPlan.js over tests/fixtures/billing_plan_cases.json.
    @Test func plansReadAsOnTheWeb() {
        let cases = Self.load("billing_plan_cases.json")["cases"]?.array ?? []
        #expect(!cases.isEmpty)
        for testCase in cases {
            let plan = BillingPlan(testCase["plan"]!) { $0 }
            let shown: JSONValue = ["title": .string(plan.title), "description": .string(plan.description), "needsPayment": .bool(plan.needsPayment)]
            #expect(shown == testCase["expected"], "\(testCase["name"]?.string ?? "")")
        }
        #expect(SettingsModel.day("2027-01-30T01:12:49Z", in: TimeZone(identifier: "America/Toronto")!) == "Jan 29, 2027")
    }

    /// client/src/utils/circuitSummaryTags.js over tests/fixtures/circuit_summary_tags_cases.json.
    @Test func circuitTagsShowAtTheirOwnLevel() {
        let cases = Self.load("circuit_summary_tags_cases.json")["cases"]?.array ?? []
        #expect(!cases.isEmpty)
        let ids = { (tags: [JSONValue]) in JSONValue.array(tags.map { $0["id"] ?? .null }) }
        for testCase in cases {
            let tags = CircuitSummaryTags(circuit: testCase["circuit"]!, instances: testCase["instances"]?.array ?? [])
            let rounds = tags.rounds.map { round -> JSONValue in
                ["tags": ids(round.tags),
                 "members": .array(round.members.map { ["activity": ids($0.activity), "set": ids($0.set)] })]
            }
            #expect(["circuit": ids(tags.circuit), "rounds": .array(rounds)] == testCase["expected"], "\(testCase["name"]?.string ?? "")")
        }
    }

    /// components/flowTree/flowTreeTimeStats.js over tests/fixtures/flow_tree_time_stats_cases.json.
    @Test func flowTreeTimeSplitMatchesTheWeb() {
        let cases = Self.load("flow_tree_time_stats_cases.json")
        let now = GoalTimeStats.date(cases["now"]?.string ?? "")!
        let children = Dictionary(uniqueKeysWithValues: (cases["shares"]?["children"]?.array ?? []).compactMap { pair -> (String, [String])? in
            guard let items = pair.array, items.count == 2, let parent = items[0].string else { return nil }
            return (parent, (items[1].array ?? []).compactMap(\.string))
        })
        let stats = GoalTimeStats.stats(from: .object(["goals": cases["shares"]?["stats"] ?? .null]))
        let shares = GoalTimeStats.siblingShares(children, stats)
        for (edgeId, expected) in cases["shares"]?["expected"]?.object ?? [:] {
            let share = shares[edgeId]
            #expect(share?.share == expected["share"]?.number, "\(edgeId)")
            #expect(share?.seconds == expected["seconds"]?.number, "\(edgeId)")
            #expect(share?.lastActivityAt == expected["lastActivityAt"]?.string, "\(edgeId)")
            #expect(share?.siblingCount == expected["siblingCount"]?.number.map(Int.init), "\(edgeId)")
            #expect(GoalTimeStats.showsShareLabel(share) == cases["labels"]?[edgeId]?.bool, "\(edgeId)")
        }
        for row in cases["share_text"]?.array ?? [] {
            #expect(GoalTimeStats.formatShare(row["share"]?.number) == row["text"]?.string)
        }
        for row in cases["durations"]?.array ?? [] {
            #expect(GoalTimeStats.formatActivityDuration(row["seconds"]?.number ?? -1) == row["text"]?.string)
        }
        for row in cases["last_activity"]?.array ?? [] {
            #expect(GoalTimeStats.formatLastActivity(row["iso"]?.string, now: now) == row["text"]?.string, "\(row["iso"]?.string ?? "nil")")
        }
        for row in cases["lines"]?.array ?? [] {
            let input = row["input"] ?? .null
            let lines = GoalTimeStats.lines(childName: input["childName"]?.string ?? "", parentName: input["parentName"]?.string ?? "",
                                            seconds: input["seconds"]?.number ?? 0, share: input["share"]?.number,
                                            lastActivityAt: input["lastActivityAt"]?.string, windowDays: input["windowDays"]?.number.map(Int.init), now: now)
            let expected = row["expected"] ?? .null
            #expect(lines == GoalTimeStats.Lines(title: expected["title"]?.string ?? "", time: expected["time"]?.string ?? "",
                                                 share: expected["share"]?.string ?? "", last: expected["last"]?.string ?? ""))
        }
    }

    /// utils/goalActivitySources.js over tests/fixtures/goal_activity_sources_cases.json.
    @Test func goalActivitySourcesMatchTheWeb() {
        let cases = Self.load("goal_activity_sources_cases.json")["cases"]?.array ?? []
        #expect(!cases.isEmpty)
        for testCase in cases {
            let activity = testCase["activity"] ?? .null
            let name = testCase["name"]?.string ?? ""
            #expect(GoalActivitySources.isDirectLink(activity) == testCase["is_direct_link"]?.bool, "\(name)")
            #expect(GoalActivitySources.inheritedCaption(activity) == testCase["inherited_caption"]?.string, "\(name)")
            #expect(GoalActivitySources.oneOffCaption(activity) == testCase["one_off_caption"]?.string, "\(name)")
        }
    }

    /// utils/goalConditionLines.js's goalMarkers and goalChartMarkers, over tests/fixtures/goal_marker_cases.json.
    @Test func goalMarkersMatchTheWeb() {
        for testCase in Self.load("goal_marker_cases.json")["cases"]?.array ?? [] {
            let goals = testCase["goals"]?.array ?? []
            let scales = (testCase["scales"]?.object ?? [:]).compactMapValues(\.string)
            let handling = testCase["setsHandling"]?.string ?? "top"
            let markers: [GoalMarkers.Marker]
            if let goalId = testCase["goalId"]?.string {
                let series = (testCase["series"]?.array ?? []).map { row in
                    (id: row["id"]?.string ?? "", threshold: row["threshold"]?.number, op: row["operator"]?.string)
                }
                markers = GoalMarkers.chartMarkers(goals, goalId: goalId, scaleByMetricId: scales, setsHandling: handling, series: series)
            } else {
                markers = GoalMarkers.markers(goals, scaleByMetricId: scales, setsHandling: handling)
            }
            let expected = (testCase["expected"]?.array ?? []).map { marker in
                (marker["key"]?.string ?? "", (marker["rules"]?.array ?? []).map { rule in
                    GoalMarkers.Rule(scaleID: rule["scaleID"]?.string ?? "", value: rule["value"]?.number ?? .nan,
                                     symbol: rule["symbol"]?.string ?? "", metricId: rule["metricId"]?.string ?? "")
                })
            }
            let name = testCase["name"]?.string ?? ""
            #expect(markers.map(\.key) == expected.map(\.0), "\(name)")
            #expect(markers.map(\.rules) == expected.map(\.1), "\(name)")
        }
    }

    @Test func plansMatchPrescriptionModel() {
        let cases = Self.load("prescription_cases.json")
        for step in cases["steps"]?.array ?? [] {
            let input = Self.optional(step["input"])
            let output: JSONValue? = switch step["op"]?.string {
            case "normalize": Prescription.normalize(input)
            case "withSetValue":
                step["name"]?.string?.contains("blank") == true
                    ? Prescription.withSetValue(input, set: 0, metricId: "m", splitId: nil, to: nil)
                    : Prescription.withSetValue(input, set: 2, metricId: "m", splitId: nil, to: 8)
            case "withFlatValue": Prescription.withFlatValue(input, metricId: "m", splitId: "s1", to: 12.5)
            case "withAddedSet": Prescription.withAddedSet(input)
            case "withRemovedSet": Prescription.withRemovedSet(input, at: 0)
            case "withNotes": Prescription.withNotes(input, "Keep it light")
            case "normalizeCircuit": Prescription.normalize(input)
            case "withDuration", "withCircuitDuration": Prescription.withDuration(input, 5400)
            case "withCircuitRoundValue": Prescription.withCircuitRoundValue(input, round: 0, slotId: "s", metricId: "m", splitId: nil, to: 8)
            case "withAddedRound": Prescription.withAddedRound(input)
            case "withRemovedRound": Prescription.withRemovedRound(input, at: 0)
            default: nil
            }
            var expected = Self.optional(step["output"])
            // The web leaves the sets before a padded one as holes (sent as null); the phone sends them empty.
            if let sets = expected?["sets"]?.array, sets.contains(where: \.isNull), var object = expected?.object {
                object["sets"] = .array(sets.map { $0.isNull ? ["metrics": [], "notes": .null] : $0 })
                expected = .object(object)
            }
            #expect(output == expected, "\(step["name"]?.string ?? "")")
        }
        for item in cases["durations"]?.array ?? [] {
            #expect(Prescription.durationText(item["seconds"]?.number) == item["output"]?.string)
        }
        for item in cases["summaries"]?.array ?? [] {
            #expect(Prescription.summary(Self.optional(item["input"])) == item["output"]?.string)
        }
        let plan: JSONValue = ["schema": 1, "sets": [["metrics": [["metric_id": "m", "split_id": .null, "value": 10]]]],
                               "metrics": [["metric_id": "f", "split_id": .null, "value": 4]]]
        for item in cases["planned"]?.array ?? [] {
            let index = item["setIndex"]?.number.map { Int($0) }
            #expect(Prescription.planned(plan, metricId: item["metricId"]?.string ?? "", setIndex: index) == item["output"]?.number)
        }
        for item in cases["evaluations"]?.array ?? [] {
            let state = Prescription.evaluate(planned: item["planned"]?.number ?? 0, actual: Self.optional(item["actual"]),
                                              higherIsBetter: item["higher_is_better"]?.bool)
            let name = switch state { case .pending: "pending"; case .met: "met"; case .under: "under" }
            #expect(name == item["output"]?.string, "\(item)")
        }
    }

    @Test func planColumnsMatchPrescriptionModel() {
        let cases = Self.load("prescription_cases.json")["columns"]?.array ?? []
        #expect(!cases.isEmpty)
        for item in cases {
            let columns = Prescription.columns(item["definition"]).map { column -> JSONValue in
                ["metric_id": .string(column.metricId), "split_id": column.splitId.map(JSONValue.string) ?? .null, "label": .string(column.label)]
            }
            #expect(JSONValue.array(columns) == item["output"])
        }
    }

    @Test func loggedSessionsMatchLoggedSessionPlan() {
        let cases = Self.load("logged_session_plan_cases.json")
        let sections = LoggedSessionPlan.sections(cases["session"]).map { section -> JSONValue in
            // The recorded definition a slot falls back to is the phone's own field.
            ["name": section["name"] ?? .null, "items": .array((section["items"]?.array ?? []).map { item in
                guard var object = item.object, let slots = object["slots"]?.array else { return item }
                object["slots"] = .array(slots.map { slot in
                    var row = slot.object ?? [:]
                    row.removeValue(forKey: "definition")
                    return .object(row)
                })
                return .object(object)
            })]
        }
        #expect(!sections.isEmpty)
        #expect(JSONValue.array(sections) == cases["sections"])
        #expect(LoggedSessionPlan.sections(nil).isEmpty)
    }

    @Test func conditionSeriesMatchGoalConditionSeries() {
        let cases = Self.load("goal_condition_series_cases.json")
        let instances = cases["instances"]?.array ?? []
        for item in cases["cases"]?.array ?? [] {
            let result = GoalConditionSeries.build(condition: Self.optional(item["condition"]), instances: instances, activity: cases["activity"])
            #expect(result.points.map(\.instanceId) == (item["points"]?.array ?? []).compactMap(\.string), "\(item["name"]?.string ?? "")")
            let expected = item["series"]?.array ?? []
            #expect(result.series.count == expected.count, "\(item["name"]?.string ?? "")")
            for (series, want) in zip(result.series, expected) {
                #expect(series.id == want["id"]?.string && series.label == want["label"]?.string && series.unit == want["unit"]?.string,
                        "\(item["name"]?.string ?? ""): \(series.label)")
                #expect(series.threshold == want["threshold"]?.number && series.op == want["operator"]?.string)
                #expect(series.data == (want["data"]?.array ?? []).map(\.number), "\(item["name"]?.string ?? ""): \(series.data)")
            }
        }
    }

    @Test func timelineEntriesReadAsNormalizeTimelineEntry() {
        for item in Self.load("goal_timeline_entry_cases.json")["cases"]?.array ?? [] {
            let entry = GoalTimelineEntry(item["item"] ?? [:])
            let want = item["entry"] ?? [:]
            let type = item["item"]?["event_type"]?.string ?? ""
            #expect(entry.eventLabel == want["eventLabel"]?.string, "\(type) label")
            #expect(entry.title == want["title"]?.string, "\(type) title")
            #expect(entry.timestamp == want["timestamp"]?.string, "\(type) timestamp")
            #expect(entry.contextText == want["contextText"]?.string, "\(type) context")
            #expect(entry.duration == want["duration"]?.string, "\(type) duration")
            if let goal = Self.optional(want["goalTitle"]) {
                #expect(entry.goalTitle?.action == goal["action"]?.string && entry.goalTitle?.level == goal["level"]?.string
                        && entry.goalTitle?.name == goal["name"]?.string, "\(type) goal title")
            } else {
                #expect(entry.goalTitle == nil, "\(type) goal title")
            }
        }
    }

    @Test func duplicationSendsWhatDuplicateProgramStructureSends() {
        let cases = Self.load("program_duplication_cases.json")
        let requests = ProgramCalendarModel.duplicationRequests(cases["source"] ?? [:], rootId: "root-1", programId: "new-1",
                                                                startDate: cases["start_date"]?.string ?? "",
                                                                goalIds: (cases["program_goal_ids"]?.array ?? []).compactMap(\.string))
        let expected = cases["requests"]?.array ?? []
        #expect(requests.count == expected.count)
        for (request, want) in zip(requests, expected) {
            #expect(request.path == want["path"]?.string)
            #expect(request.body == want["body"], "\(request.path): \(request.body)")
        }
    }
}
