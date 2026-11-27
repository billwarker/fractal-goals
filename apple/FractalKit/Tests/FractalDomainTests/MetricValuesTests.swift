import FractalAPI
import Foundation
import Testing
@testable import FractalDomain

/// The answers client/src/utils/sessionActivityMetrics.js and timeExpressions.js give for the same input.
@Suite("Metric values and typed times, as the web reads and stores them")
struct MetricValuesTests {
    let number: JSONValue = ["input_type": "number", "precision": 2]
    let integer: JSONValue = ["input_type": "integer", "min_value": 0]
    let duration: JSONValue = ["input_type": "duration"]

    @Test func fieldsShowStoredValuesAtTheMetricsPrecision() {
        #expect(MetricValues.inputText(number, 162) == "162.00")
        #expect(MetricValues.inputText(integer, "7.9") == "7")
        #expect(MetricValues.inputText(duration, 95) == "01:35")
        #expect(MetricValues.inputText(number, .null) == "")
    }

    @Test func typedValuesAreStoredAsTheWebStoresThem() {
        #expect(MetricValues.storage(number, " 12.345 ") == "12.35")
        #expect(MetricValues.storage(number, "2.5*4") == "10")
        #expect(MetricValues.storage(number, "(5+5)÷2") == "5")
        #expect(MetricValues.storage(integer, "-3") == "0")
        #expect(MetricValues.storage(integer, "7.9") == "7")
        #expect(MetricValues.storage(duration, "1:30") == "90")
        #expect(MetricValues.storage(number, "") == "")
        #expect(MetricValues.storage(number, "abc") == nil)
    }

    @Test func emptySetsCarryEachMetricsDefault() {
        let definition: JSONValue = ["metric_definitions": [["id": "m1", "input_type": "number", "default_value": 5], ["id": "m2"]]]
        let set = MetricValues.emptySet(definition, id: "s")
        #expect(set["metrics"] == [["metric_id": "m1", "value": "5"], ["metric_id": "m2", "value": ""]])
    }

    @Test func countdownLengths() {
        #expect(MetricValues.targetDuration("30m") == 1800)
        #expect(MetricValues.targetDuration("1h30m") == 5400)
        #expect(MetricValues.targetDuration("2:30") == 150)
        #expect(MetricValues.targetDuration("45") == nil)
        #expect(MetricValues.targetDuration("30m1h") == nil)
        #expect(MetricValues.targetDuration("+10m") == nil)
    }

    @Test func adjustments() throws {
        let base = Date(timeIntervalSince1970: 1_000)
        #expect(try TimeExpression.resolve("+10m", base: base) == base.addingTimeInterval(600))
        #expect(try TimeExpression.resolve("now - 30m", base: nil, now: base) == base.addingTimeInterval(-1800))
        #expect(throws: (any Error).self) { try TimeExpression.resolve("10m", base: base) }
    }
}
