// @vitest-environment node
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

import { effectiveGoalIdsByActivity, goalRecordsFromTree } from '../effectiveGoalActivities';

const { cases } = JSON.parse(readFileSync(resolve(__dirname, '../../../../tests/fixtures/effective_goal_activities_cases.json'), 'utf8'));

describe('effectiveGoalIdsByActivity', () => {
    it.each(cases.map((testCase) => [testCase.name, testCase]))('%s (shared with the server and the iPhone)', (_, testCase) => {
        expect(effectiveGoalIdsByActivity({
            goals: testCase.goals,
            groups: testCase.groups,
            activities: testCase.activities,
            activityIds: Object.keys(testCase.expected),
        })).toEqual(testCase.expected);
    });

    it('reads goal records from a serialized tree', () => {
        const tree = { id: 'root', attributes: { associated_activity_ids: ['a'] }, children: [
            { id: 'child', attributes: { inherit_parent_activities: true, associated_activity_group_ids: ['g'] }, children: [] },
        ] };
        expect(goalRecordsFromTree(tree)).toEqual(expect.arrayContaining([
            { id: 'root', parent_id: null, inherit_parent_activities: false, associated_activity_ids: ['a'], associated_activity_group_ids: [] },
            { id: 'child', parent_id: 'root', inherit_parent_activities: true, associated_activity_ids: [], associated_activity_group_ids: ['g'] },
        ]));
    });
});
