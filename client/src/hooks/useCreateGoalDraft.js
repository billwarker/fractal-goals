import { useCallback, useEffect, useState } from 'react';

import { DRAFT_NEW_GOAL_ID } from '../components/flowTree/flowTreeTreeUtils';

/**
 * Coordinates create-mode transient state for GoalDetailModal:
 * - Draft sibling sequence (reset on parent/level change, sent with the goal)
 * - Live FlowTree preview draft emitted via `onDraftGoalChange`
 */
export default function useCreateGoalDraft({
    mode,
    parentGoal,
    parentType,
    selectedChildType,
    isPickingLevel,
    name,
    icon = null,
    description,
    deadline,
    startedAt,
    goalType,
    levelConfig,
    draftGoalIsSmart,
    onDraftGoalChange,
}) {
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
            icon: icon || null,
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
        icon,
        isPickingLevel,
        mode,
        name,
        onDraftGoalChange,
        startedAt,
    ]);

    useEffect(() => () => onDraftGoalChange?.(null), [onDraftGoalChange]);

    return {
        draftSequence,
        setDraftSequence,
    };
}
