// @vitest-environment node
import { describe, expect, it } from 'vitest';

import { getBranchActivityScope } from '../branchActivityScope';

const treeData = {
    id: 'root',
    name: 'Ultimate',
    type: 'UltimateGoal',
    associated_activity_group_ids: ['grp-root-only'],
    children: [
        {
            id: 'lt-songs',
            name: 'Repertoire',
            type: 'LongTermGoal',
            associated_activity_group_ids: ['grp-songs'],
            children: [
                {
                    id: 'mt-europa',
                    name: 'Europa',
                    type: 'MidTermGoal',
                    associated_activity_group_ids: ['grp-europa-sub'],
                    children: [],
                },
            ],
        },
        {
            id: 'lt-other',
            name: 'Other Branch',
            type: 'LongTermGoal',
            associated_activity_group_ids: ['grp-other'],
            children: [],
        },
    ],
};

const activityGroups = [
    { id: 'grp-root-only', name: 'Root Only', parent_id: null },
    { id: 'grp-songs', name: 'Songs', parent_id: null },
    { id: 'grp-europa-sub', name: 'Europa Sub', parent_id: 'grp-songs' },
    { id: 'grp-other', name: 'Other', parent_id: null },
];

const activityDefinitions = [
    { id: 'a-root', name: 'Root Activity', associated_goal_ids: ['root'], group_id: 'grp-root-only' },
    { id: 'a-grandparent', name: 'Repertoire Only', associated_goal_ids: ['lt-songs'], group_id: 'grp-songs' },
    { id: 'a-europa', name: 'Europa Solo', associated_goal_ids: ['mt-europa'], group_id: null },
    { id: 'a-sub', name: 'Europa Arpeggio', associated_goal_ids: [], group_id: 'grp-europa-sub' },
    { id: 'a-other', name: 'Other Activity', associated_goal_ids: ['lt-other'], group_id: 'grp-other' },
];

describe('getBranchActivityScope', () => {
    it('includes only the parent goal associations while excluding grandparent, root, and sibling branches', () => {
        const result = getBranchActivityScope({
            treeData,
            parentGoalId: 'mt-europa',
            activityDefinitions,
            activityGroups,
        });

        expect(result.hasBranchScope).toBe(true);
        expect(result.activities.map((a) => a.id)).toEqual(['a-europa', 'a-sub']);
        expect(result.activityGroups.map((g) => g.id)).toEqual(['grp-songs', 'grp-europa-sub']);
    });

    it('returns empty branch scope when creating directly under the root UltimateGoal', () => {
        const result = getBranchActivityScope({
            treeData,
            parentGoalId: 'root',
            activityDefinitions,
            activityGroups,
        });

        expect(result.hasBranchScope).toBe(false);
        expect(result.activities).toEqual([]);
        expect(result.activityGroups).toEqual([]);
    });
});
