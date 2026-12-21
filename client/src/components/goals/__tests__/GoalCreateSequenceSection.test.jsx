import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';

import GoalCreateSequenceSection from '../GoalCreateSequenceSection';
import { DRAFT_NEW_GOAL_ID } from '../../flowTree/flowTreeTreeUtils';

vi.mock('../../../contexts/GoalLevelsContext', () => ({
    useGoalLevels: () => ({
        getGoalIcon: () => 'triangle',
        getGoalColor: () => '#8b5cf6',
        getGoalSecondaryColor: () => '#4c1d95',
    }),
}));

const parentGoal = {
    id: 'parent-1',
    name: 'Parent Goal',
    type: 'ShortTermGoal',
    children: [
        { id: 'sib-1', name: 'First Sibling', type: 'ImmediateGoal', level_id: 'lvl-imm', completed: false },
        { id: 'sib-2', name: 'Tracked A', type: 'ImmediateGoal', level_id: 'lvl-imm', sequence_track_id: 'track-1', sequence_position: 1, completed: false },
        { id: 'sib-3', name: 'Tracked B', type: 'ImmediateGoal', level_id: 'lvl-imm', sequence_track_id: 'track-1', sequence_position: 2, completed: false },
    ],
};

const treeData = {
    id: 'root-1',
    name: 'Root',
    type: 'UltimateGoal',
    children: [parentGoal],
};

describe('GoalCreateSequenceSection', () => {
    it('adds an unsequenced sibling, reorders steps, and joins an existing sequence track', () => {
        const onDraftSequenceChange = vi.fn();
        const { rerender } = render(
            <GoalCreateSequenceSection
                treeData={treeData}
                parentGoal={parentGoal}
                goalType="ImmediateGoal"
                levelConfig={{ id: 'lvl-custom-override' }}
                goalName="My New Goal"
                goalColor="#8b5cf6"
                goalSecondaryColor="#4c1d95"
                goalIcon="triangle"
                goalIsSmart={false}
                draftSequence={null}
                onDraftSequenceChange={onDraftSequenceChange}
            />
        );

        fireEvent.click(screen.getByRole('button', { name: 'Add First Sibling' }));
        expect(onDraftSequenceChange).toHaveBeenCalledWith({
            trackId: null,
            stepIds: [DRAFT_NEW_GOAL_ID, 'sib-1'],
        });

        // Rerender with the drafted sequence and reorder
        rerender(
            <GoalCreateSequenceSection
                treeData={treeData}
                parentGoal={parentGoal}
                goalType="ImmediateGoal"
                levelConfig={{ id: 'lvl-imm' }}
                goalName="My New Goal"
                goalColor="#8b5cf6"
                goalSecondaryColor="#4c1d95"
                goalIcon="triangle"
                goalIsSmart={false}
                draftSequence={{ trackId: null, stepIds: [DRAFT_NEW_GOAL_ID, 'sib-1'] }}
                onDraftSequenceChange={onDraftSequenceChange}
            />
        );
        fireEvent.click(screen.getByRole('button', { name: 'Move First Sibling earlier' }));
        expect(onDraftSequenceChange).toHaveBeenLastCalledWith({
            trackId: null,
            stepIds: ['sib-1', DRAFT_NEW_GOAL_ID],
        });

        // Join existing track
        fireEvent.click(screen.getByRole('button', { name: /Join sequence/ }));
        expect(onDraftSequenceChange).toHaveBeenLastCalledWith({
            trackId: 'track-1',
            stepIds: ['sib-2', 'sib-3', DRAFT_NEW_GOAL_ID],
        });
    });

    it('shows an empty message when there are no same-level siblings', () => {
        const emptyParent = { id: 'p-empty', name: 'Empty', type: 'ShortTermGoal', children: [] };
        render(
            <GoalCreateSequenceSection
                treeData={emptyParent}
                parentGoal={emptyParent}
                goalType="ImmediateGoal"
                levelConfig={{ id: 'lvl-imm' }}
                goalName=""
                goalColor="#8b5cf6"
                goalSecondaryColor="#4c1d95"
                goalIcon="triangle"
                goalIsSmart={false}
                draftSequence={null}
                onDraftSequenceChange={vi.fn()}
            />
        );
        expect(screen.getByText('No sibling goals at this level to sequence with.')).toBeInTheDocument();
    });
});
