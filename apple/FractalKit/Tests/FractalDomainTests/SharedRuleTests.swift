import Foundation
import Testing
@testable import FractalDomain

@Suite("Rules shared with the server and the web")
struct SharedRuleTests {
    @Test func circuitIdsMatchTheServer() throws {
        let vectors = try cases("circuit_id_vectors.json", key: "vectors")
        #expect(vectors.count > 5)
        for vector in vectors {
            let parent = vector["parent"] as! String
            let arg = vector["arg"]!
            let text = "\(arg)"
            let number = (arg as? NSNumber)?.intValue ?? 0
            let derived: String = switch vector["fn"] as! String {
            case "run_slot_id": CircuitIds.runSlotId(run: parent, sourceSlot: text)
            case "run_slot_instance_id": CircuitIds.runSlotInstanceId(run: parent, sourceSlot: text)
            case "initial_round_id": CircuitIds.initialRoundId(run: parent, roundNumber: number)
            case "round_member_id": CircuitIds.roundMemberId(round: parent, runSlot: text)
            case "round_member_set_id": CircuitIds.roundMemberSetId(round: parent, runSlot: text)
            case "round_member_instance_id": CircuitIds.roundMemberInstanceId(round: parent, runSlot: text)
            case "activity_metric_id": CircuitIds.activityMetricId(activity: parent, index: number)
            case "activity_split_id": CircuitIds.activitySplitId(activity: parent, index: number)
            case "planned_set_id": CircuitIds.plannedSetId(instance: parent, index: number)
            default: "unknown derivation"
            }
            #expect(derived == vector["expected"] as? String, "\(vector["fn"]!)(\(parent), \(arg))")
        }
    }

    @Test func tagNamesNormaliseLikeTheCatalog() throws {
        for entry in try cases("tag_name_normalization_cases.json") {
            let input = entry["input"] as! String
            #expect(TagNames.canonical(input) == entry["display"] as? String)
            #expect(TagNames.normalized(input) == entry["normalized"] as? String)
        }
    }

    @Test func noteCategoriesMatch() throws {
        let expected = try cases("note_categories.json").map {
            NoteCategories.Category(value: $0["value"] as! String, label: $0["label"] as! String,
                                    contextTypes: $0["context_types"] as! [String])
        }
        #expect(NoteCategories.categories == expected)
        #expect(NoteCategories.category(forContext: "circuit_round") == "sessions")
        #expect(NoteCategories.category(forContext: "unknown") == nil)
    }

    @Test func themeScheduleResolvesLikeTheWeb() throws {
        for entry in try cases("theme_schedule_cases.json") {
            let name = entry["name"] as! String
            let raw = entry["preference"] as? [String: Any]
            let preference = ThemePreference(mode: raw?["mode"] as? String, darkFrom: raw?["darkFrom"] as? String,
                                             lightFrom: raw?["lightFrom"] as? String)
            let now = ThemePreference.minutes(entry["now"] as! String)!
            let theme = preference.theme(atMinute: now, systemPrefersLight: entry["systemPrefersLight"] as! Bool)
            #expect(theme.rawValue == entry["theme"] as? String, "\(name)")
            let next = preference.minutesUntilNextSwitch(fromMinute: now).map { wait -> String in
                let at = now + wait
                let clock = String(format: "%02d:%02d", (at % 1440) / 60, at % 60)
                return at >= 1440 ? "\(clock)+1" : clock
            }
            #expect(next == entry["next"] as? String, "\(name)")
        }
    }

    @Test func deadlineWarningsMatchTheServer() throws {
        for entry in try cases("goal_deadline_cases.json") {
            let context = entry["context"] as? [String: Any] ?? [:]
            let horizon = { (key: String) -> (amount: Int?, unit: String?)? in
                guard let pair = context[key] as? [Any] else { return nil }
                return ((pair[0] as? NSNumber)?.intValue, pair[1] as? String)
            }
            let warnings = GoalDeadlineRules.warnings(
                for: entry["deadline"] as? String,
                context: .init(parentDeadline: context["parent_deadline"] as? String,
                               childDeadlines: (context["child_deadlines"] as? [Any] ?? []).map { $0 as? String },
                               startedAt: context["started_at"] as? String,
                               horizonMin: horizon("horizon_min"), horizonMax: horizon("horizon_max"),
                               programStart: context["program_start"] as? String,
                               programEnd: context["program_end"] as? String))
            let described = warnings.map { warning -> [String: String] in
                switch warning {
                case .outsideProgram(let start, let end): ["code": "outside_program", "program_start": start, "program_end": end]
                case .beforeHorizon(let earliest): ["code": "before_horizon", "earliest": earliest]
                case .afterHorizon(let latest): ["code": "after_horizon", "latest": latest]
                case .afterParent(let parent): ["code": "after_parent", "parent_deadline": parent]
                case .childrenAfter(let count, let latest): ["code": "children_after", "count": "\(count)", "latest": latest]
                }
            }
            let expected = (entry["expected"] as! [[String: Any]]).map { $0.mapValues { "\($0)" } }
            #expect(described == expected, "\(entry["name"]!)")
        }
    }
}

@Suite("Review and media rules shared with the server")
struct ReviewAndMediaTests {
    @Test func nextReviewMatchesTheServer() throws {
        for entry in try cases("goal_review_cases.json") {
            let cadence = (entry["cadence"] as? [String: Any]).map {
                GoalReview.Cadence(value: ($0["value"] as! NSNumber).intValue, unit: $0["unit"] as! String)
            }
            let pauses = (entry["pauses"] as! [[Any]]).map { ($0[0] as! String, $0[1] as? String) }
            let result = GoalReview.nextReviewDate(anchor: entry["anchor"] as! String, cadence: cadence, pauses: pauses,
                                                   today: entry["today"] as! String)
            let expected = entry["expected"] as! [String: Any]
            #expect(result.nextReviewOn == expected["next_review_on"] as? String, "\(entry["name"]!)")
            #expect(result.pausedDays == (expected["paused_days"] as! NSNumber).intValue, "\(entry["name"]!)")
        }
    }

    @Test func missedDeadlinesMatchTheWeb() throws {
        for entry in try cases("goal_missed_deadline_cases.json") {
            let missed = GoalReview.isDeadlineMissed(deadline: entry["deadline"] as? String, completed: entry["completed"] as! Bool,
                                                     paused: entry["paused"] as! Bool, lastReviewedOn: entry["last_reviewed_on"] as? String,
                                                     today: entry["today"] as! String)
            #expect(missed == entry["expected"] as! Bool, "\(entry["name"]!)")
        }
    }

    @Test func mediaTypesMatchTheServer() throws {
        let table = try fixture("media_types.json") as! [String: [String: Any]]
        #expect(Set(table.keys) == Set(MediaTypes.all.map(\.type)))
        for (type, spec) in MediaTypes.all {
            #expect(spec.kind == table[type]!["kind"] as? String)
            #expect(spec.extensions == table[type]!["extensions"] as? [String])
            #expect(spec.aliases == table[type]!["aliases"] as? [String])
        }
        #expect(MediaTypes.canonical(type: "audio/x-m4a", name: "Take 2.M4A") == "audio/mp4")
        #expect(MediaTypes.canonical(type: "", name: "a.opus") == "audio/ogg")
        #expect(MediaTypes.canonical(type: "image/png", name: "a.jpg") == nil)
    }

    @Test func cadencesRead() {
        #expect(GoalReview.describe(.init(value: 1, unit: "months")) == "every month")
        #expect(GoalReview.describe(.init(value: 3, unit: "weeks")) == "every 3 weeks")
        #expect(GoalReview.isDue(nextReviewOn: "2026-11-25T00:00:00Z", today: "2026-11-25"))
        #expect(!GoalReview.isDue(nextReviewOn: "2026-11-26", today: "2026-11-25"))
    }
}

@Suite("Goal timing, as the web words it")
struct GoalTimingTests {
    @Test func dueDatesRead() {
        #expect(GoalTiming.due(deadline: "2026-11-25T00:00:00Z", today: "2026-11-25")?.label == "Today")
        let soon = GoalTiming.due(deadline: "2026-11-30", today: "2026-11-25")
        #expect(soon?.label == "5d" && soon?.tone == .soon && soon?.description == "Due Nov 30, 2026 (in 5 days)")
        #expect(GoalTiming.due(deadline: "2026-11-22", today: "2026-11-25")?.label == "-3d")
        #expect(GoalTiming.due(deadline: "2027-02-25", today: "2026-11-25")?.label == "3.0mo")
        #expect(GoalTiming.due(deadline: "2027-11-20", today: "2026-11-25")?.label == "11.8mo")
        #expect(GoalTiming.due(deadline: "2027-11-26", today: "2026-11-25")?.label == "1.0y")
        #expect(GoalTiming.due(deadline: nil, today: "2026-11-25") == nil)
        #expect(GoalTiming.formatDueDate("2027-01-03", today: "2026-11-25") == "Jan 3, 2027")
    }

    @Test func agesRead() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(GoalTiming.ageLabel(createdAt: now.addingTimeInterval(-3 * 86_400), now: now) == "3d")
        #expect(GoalTiming.ageLabel(createdAt: now.addingTimeInterval(-10 * 86_400), now: now) == "1.4w")
        #expect(GoalTiming.ageLabel(createdAt: now.addingTimeInterval(-400 * 86_400), now: now) == "1.1y")
    }
}

@Suite("A program's goal window, as programGoalWindow.js and the server decide it")
struct ProgramGoalWindowTests {
    @Test func completionsOutsideTheProgramLeaveItsWindow() throws {
        for item in try cases("program_goal_window_cases.json") {
            let eligible = ProgramGoalWindow.isGoalInWindow(completed: item["completed"] as! Bool,
                                                            completedAt: item["completed_at"] as? String,
                                                            start: "2026-05-22", end: "2026-08-31")
            #expect(eligible == item["eligible"] as? Bool, "\(item["name"]!)")
        }
    }

    @Test func statusAndExpansion() {
        let now = ISO8601DateFormatter().date(from: "2026-06-01T12:00:00Z")!
        #expect(ProgramGoalWindow.status(start: "2026-05-22", end: "2026-08-31", on: now) == .active)
        #expect(ProgramGoalWindow.status(start: "2026-07-01", end: "2026-08-31", on: now) == .upcoming)
        #expect(ProgramGoalWindow.status(start: nil, end: "2026-08-31", on: now) == .inactive)
        #expect(ProgramGoalWindow.expand(["a"], children: ["a": ["b", "c"], "b": ["d"]]) == ["a", "b", "d", "c"])
    }
}
