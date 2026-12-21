// @vitest-environment node
import { describe, expect, it } from 'vitest';

import { applySequenceDraft, DRAFT_NEW_GOAL_ID, injectDraftGoal } from '../flowTreeTreeUtils';
import { buildGraphPresentation } from '../flowTreeGraphUtils';

const sampleTree = {
    id: 'root',
    name: 'Root',
    type: 'UltimateGoal',
    children: [
        {
            id: 'parent',
            name: 'Parent',
            type: 'LongTermGoal',
            children: [
                { id: 'sib-1', name: 'Sibling 1', type: 'MidTermGoal', level_id: 'lvl-mid', children: [] },
            ],
        },
        {
            id: 'other',
            name: 'Other Branch',
            type: 'LongTermGoal',
            children: [],
        },
    ],
};

describe('FlowTree draft goal preview', () => {
    it('injects a semi-transparent draft child under the focused parent without mutating treeData', () => {
        const draftGoal = {
            id: DRAFT_NEW_GOAL_ID,
            parent_id: 'parent',
            name: 'Draft Child',
            type: 'MidTermGoal',
            level_id: 'lvl-mid',
            deadline: '2027-03-01',
            is_smart: true,
        };

        const augmented = injectDraftGoal(sampleTree, draftGoal);
        expect(sampleTree.children[0].children).toHaveLength(1);
        expect(augmented.children[0].children).toHaveLength(2);

        const { nodes, edges } = buildGraphPresentation({
            treeData: augmented,
            selectedNodeId: 'parent',
            viewSettings: { fadeInactiveBranches: true },
            evidenceGoalIds: new Set(),
            allowedGoalIds: new Set(['root', 'parent', 'sib-1']),
            isMobile: false,
            layoutMode: 'tree',
        });

        // Focused on parent: other branch is excluded, draft child is included even with allowedGoalIds
        const nodeIds = nodes.map((n) => n.id);
        expect(nodeIds).toEqual(expect.arrayContaining(['root', 'parent', 'sib-1', DRAFT_NEW_GOAL_ID]));
        expect(nodeIds).not.toContain('other');

        const draftNode = nodes.find((n) => n.id === DRAFT_NEW_GOAL_ID);
        expect(draftNode.data.isDraft).toBe(true);
        expect(draftNode.data.label).toBe('Draft Child');
        expect(draftNode.data.deadline).toBe('2027-03-01');
        expect(draftNode.data.isSmart).toBe(true);
        expect(draftNode.data.onAddChild).toBeNull();
        expect(draftNode.style.opacity).toBeCloseTo(0.52);

        const draftEdge = edges.find((e) => e.source === 'parent' && e.target === DRAFT_NEW_GOAL_ID);
        expect(draftEdge).toBeDefined();
        expect(draftEdge.className).toContain('draft-edge');
        expect(draftEdge.style.opacity).toBeCloseTo(0.52);
        expect(draftEdge.style.strokeDasharray).toBe('6 4');
    });

    it('previews drafted sequence numbers and arrows on the draft node', () => {
        const augmented = applySequenceDraft(
            injectDraftGoal(sampleTree, {
                id: DRAFT_NEW_GOAL_ID,
                parent_id: 'parent',
                name: 'Draft Child',
                type: 'MidTermGoal',
                level_id: 'lvl-mid',
            }),
            { trackId: null, stepIds: ['sib-1', DRAFT_NEW_GOAL_ID] },
        );

        const { nodes, edges } = buildGraphPresentation({
            treeData: augmented,
            selectedNodeId: 'parent',
            isMobile: false,
            layoutMode: 'tree',
        });

        expect(nodes.find((n) => n.id === 'sib-1').data.sequencePosition).toBe(1);
        expect(nodes.find((n) => n.id === DRAFT_NEW_GOAL_ID).data.sequencePosition).toBe(2);

        const seqArrow = edges.find((e) => e.id === `sequence-sib-1-${DRAFT_NEW_GOAL_ID}`);
        expect(seqArrow).toBeDefined();
        expect(seqArrow.style.opacity).toBeCloseTo(0.6);
    });
});
