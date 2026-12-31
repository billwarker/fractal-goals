/** Creating a goal: cases the web's helpers work out, for the iPhone app's ports (src/utils/__tests__/sharedGoalCreateCases.test.js). */
import { addDraftSequenceSibling, stepStatus } from '../src/components/goals/GoalCreateSequenceSection.jsx';
import { buildLiveSmartGoal } from '../src/components/goals/goalDetailUtils.js';
import { DRAFT_NEW_GOAL_ID } from '../src/components/flowTree/flowTreeTreeUtils.js';
import { getBranchActivityScope } from '../src/utils/branchActivityScope.js';
import { createDetailsErrors, createStepForField, parentCapacityMessage } from '../src/utils/goalCreateRules.js';
import { calculateSMARTStatus } from '../src/utils/smartHelpers.js';

export function smartDraftCases() {
    const base = {
        description: '', completionCondition: 'manual', activityIds: [], deadline: '', reviewsOn: true,
        level: { uses_reviews: false, review_cadence_value: null },
    };
    const drafts = {
        'an empty draft': {},
        'spaces are not a description': { description: '   ' },
        'everything': { description: 'Why', completionCondition: 'children', activityIds: ['a'], deadline: '2099-01-01' },
        'manual completion is not measurable': { description: 'Why', activityIds: ['a'], deadline: '2099-01-01' },
        'a threshold describes the goal': { completionCondition: 'activity_threshold' },
        'child goals make it achievable': { completionCondition: 'children' },
        'no activities is not achievable': { completionCondition: 'activity_threshold', deadline: '2099-01-01' },
        'a reviewing level with a cadence': { level: { uses_reviews: true, review_cadence_value: 2 } },
        'a reviewing level without a cadence': { level: { uses_reviews: true, review_cadence_value: null } },
        'reviews turned off': { reviewsOn: false, level: { uses_reviews: true, review_cadence_value: 2 } },
    };
    return Object.entries(drafts).map(([name, change]) => {
        const draft = { ...base, ...change };
        const goal = buildLiveSmartGoal({}, {
            description: draft.description, completionCondition: draft.completionCondition,
            associatedActivityIds: draft.activityIds, deadline: draft.deadline, inheritParentActivities: false,
            reviewsOn: draft.reviewsOn, reviewLevel: draft.level,
        });
        return { name, draft, expected: calculateSMARTStatus(goal) };
    });
}

export function sequenceCases() {
    const step = (id, completed = false) => ({ id, completed, isDraft: id === DRAFT_NEW_GOAL_ID });
    const draft = step(DRAFT_NEW_GOAL_ID);
    const inputs = {
        'the new goal stays last': [[draft], step('a')],
        'a second sibling joins ahead of the new goal': [[step('a'), draft], step('b')],
        'a done sibling goes before the first open step': [[step('a'), draft], step('b', true)],
        'a done sibling follows other done ones': [[step('a', true), step('b'), draft], step('c', true)],
        'a done sibling alone with the new goal': [[draft], step('a', true)],
        'once the new goal is moved, siblings go to the end': [[draft, step('a')], step('b')],
    };
    return Object.entries(inputs).map(([name, [steps, candidate]]) => {
        const ids = addDraftSequenceSibling(steps, candidate);
        const after = ids.map((id) => [...steps, candidate].find((item) => item.id === id));
        const activeId = after.find((item) => !item.completed)?.id;
        return { name, steps, candidate, expected: ids, statuses: after.map((item) => stepStatus(item, activeId)) };
    });
}

export function branchScopeCases() {
    const activityGroups = [
        { id: 'top' }, { id: 'linked', parent_id: 'top' }, { id: 'nested', parent_id: 'linked' }, { id: 'other' },
        { id: 'claims', associated_goal_ids: ['p'] },
    ];
    const activityDefinitions = [
        { id: 'in-linked', group_id: 'linked' }, { id: 'in-nested', group_id: 'nested' }, { id: 'elsewhere', group_id: 'other' },
        { id: 'fetched', group_id: 'other' }, { id: 'direct', associated_goal_ids: ['p'] }, { id: 'claimed', group_id: 'claims' },
        { id: 'loose' },
    ];
    const inputs = {
        'nothing linked': { parentGoalId: 'q' },
        'the fractal itself has no scope': { parentGoalId: 'root', fetchedParentActivities: [{ id: 'loose' }] },
        'a linked group brings its subgroups and shows its ancestors': { parentGoalId: 'q', fetchedParentGroups: [{ id: 'linked' }] },
        'activities the server listed': { parentGoalId: 'q', fetchedParentActivities: [{ id: 'fetched' }] },
        'links named by the library itself': { parentGoalId: 'p' },
        'a group the library no longer has': { parentGoalId: 'q', fetchedParentGroups: [{ id: 'gone' }] },
    };
    return Object.entries(inputs).map(([name, input]) => {
        const scope = getBranchActivityScope({ treeData: { id: 'root', children: [] }, activityDefinitions, activityGroups, ...input });
        return {
            name, rootId: 'root', activityDefinitions, activityGroups, ...input,
            expected: { activityIds: scope.activities.map((a) => a.id).sort(), groupIds: scope.activityGroups.map((g) => g.id).sort() },
        };
    });
}

export function createRuleCases() {
    const fields = ['name', 'description', 'deadline', 'started_at', 'type', 'level_id', 'parent_id', 'activity_ids', 'group_ids',
        'activity_definition_id', 'condition', 'condition.rules.0.value', 'completion_condition', 'sequence', 'sequence.goal_ids', 'id', 'mystery'];
    const details = [
        { name: '', description: '', descriptionRequired: false }, { name: '  ', description: ' ', descriptionRequired: true },
        { name: 'Goal', description: '', descriptionRequired: true }, { name: 'Goal', description: 'Why', descriptionRequired: true },
    ];
    const capacity = [[0, null], [0, 0], [1, 1], [2, 2], [1, 2], [5, 3]];
    return {
        steps: fields.map((field) => ({ field, step: createStepForField(field) })),
        details: details.map((input) => ({ input, expected: createDetailsErrors(input) })),
        capacity: capacity.map(([count, limit]) => ({
            name: 'Music', count, limit,
            expected: parentCapacityMessage(
                { id: 'p', name: 'Music', children: Array.from({ length: count }, (_, index) => ({ id: `c${index}`, name: 'c' })) },
                { max_children: limit }, null,
            ),
        })),
    };
}
