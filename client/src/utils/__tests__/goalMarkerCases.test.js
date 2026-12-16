// @vitest-environment node
import { describe, expect, it } from 'vitest';

import fixture from '../../../../tests/fixtures/goal_marker_cases.json';
import { goalChartMarkers, goalMarkers } from '../goalConditionLines';

// The shared cases (tests/fixtures/goal_marker_cases.json): the iPhone app's GoalMarkers checks the same ones.
describe('goals marked on a chart', () => {
    it.each(fixture.cases.map((testCase) => [testCase.name, testCase]))('%s', (_name, testCase) => {
        const markers = testCase.goalId !== undefined
            ? goalChartMarkers(testCase.goals, testCase.goalId, testCase.scales, testCase.setsHandling, testCase.series ?? [])
            : goalMarkers(testCase.goals, testCase.scales, testCase.setsHandling);
        expect(markers.map(({ key, rules }) => ({ key, rules }))).toEqual(testCase.expected);
    });
});
