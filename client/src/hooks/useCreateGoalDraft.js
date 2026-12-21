import { useCallback, useEffect, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';

import { DRAFT_NEW_GOAL_ID } from '../components/flowTree/flowTreeTreeUtils';
import { fractalApi } from '../utils/api';
import { refreshGoalReadModels } from '../utils/goalTreeCache';
import { logError } from '../utils/logger';
import notify from '../utils/notify';
import { queryKeys } from './queryKeys';

/**
 * Coordinates create-mode transient state for GoalDetailModal:
 * - Draft sibling sequence (reset on parent/level change, persisted after goal creation)
 * - Live FlowTree preview draft emitted via `onDraftGoalChange`
 */
export default function useCreateGoalDraft({
    mode,
    rootId,
    parentGoal,
    parentType,
    selectedChildType,
    isPickingLevel,
    name,
    description,
    deadline,
    startedAt,
    goalType,
    levelConfig,
    draftGoalIsSmart,
    onDraftGoalChange,
}) {
    const queryClient = useQueryClient();
    const createParentId = parentGoal?.attributes?.id || parentGoal?.id || null;
    const draftLevelId = levelConfig?.id ?? null;
    const draftLevelName = levelConfig?.name ?? null;
    // Scope drafted sequence to the current create context so changing parent or level starts fresh.
    const sequenceScopeKey = `${mode}:${createParentId ?? ''}:${parentType ?? ''}:${selectedChildType ?? ''}`;
    const [scopedSequence, setScopedSequence] = useState({ key: sequenceScopeKey, value: null });
    const draftSequence = scopedSequence.key === sequenceScopeKey ? scopedSequence.value : null;
    const setDraftSequence = useCallback((nextValue) => {
        setScopedSequence((prev) => {
            const current = prev.key === sequenceScopeKey ? prev.value : null;
            const resolved = typeof nextValue === 'function' ? nextValue(current) : nextValue;
            return { key: sequenceScopeKey, value: resolved };
        });
    }, [sequenceScopeKey]);

    useEffect(() => {
        if (!onDraftGoalChange) return undefined;
        if (mode !== 'create' || isPickingLevel || !createParentId) {
            onDraftGoalChange(null);
            return undefined;
        }
        onDraftGoalChange({
            id: DRAFT_NEW_GOAL_ID,
            parent_id: createParentId,
            name: name.trim() || 'New Goal',
            type: goalType,
            level_id: draftLevelId,
            level_name: draftLevelName,
            deadline: deadline || null,
            started_at: startedAt || null,
            description,
            is_smart: draftGoalIsSmart,
            sequenceDraft: draftSequence,
        });
        return undefined;
    }, [
        createParentId,
        deadline,
        description,
        draftGoalIsSmart,
        draftLevelId,
        draftLevelName,
        draftSequence,
        goalType,
        isPickingLevel,
        mode,
        name,
        onDraftGoalChange,
        startedAt,
    ]);

    useEffect(() => () => onDraftGoalChange?.(null), [onDraftGoalChange]);

    const persistDraftSequence = useCallback(async (newGoalId) => {
        const hasPendingSequence = Boolean(
            newGoalId
            && rootId
            && draftSequence?.stepIds?.length >= 2
            && draftSequence.stepIds.includes(DRAFT_NEW_GOAL_ID)
        );
        if (!hasPendingSequence) return;

        const resolvedStepIds = draftSequence.stepIds.map((id) => (
            id === DRAFT_NEW_GOAL_ID ? String(newGoalId) : id
        ));
        try {
            if (draftSequence.trackId) {
                await fractalApi.setSequenceSteps(rootId, draftSequence.trackId, resolvedStepIds);
            } else if (createParentId) {
                await fractalApi.createSequenceTrack(rootId, createParentId, resolvedStepIds);
            }
            await refreshGoalReadModels(queryClient, queryKeys, rootId);
        } catch (seqErr) {
            logError('Goal sequence persistence failed:', seqErr);
            notify.error('Goal created, but failed to save sequence');
        }
    }, [createParentId, draftSequence, queryClient, rootId]);

    return {
        draftSequence,
        setDraftSequence,
        persistDraftSequence,
    };
}
