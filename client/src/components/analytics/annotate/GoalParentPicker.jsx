import React, { useMemo, useRef } from 'react';

import { useActivityGroups } from '../../../hooks/useActivityQueries';
import { effectiveGoalIdsByActivity, goalRecordsFromTree } from '../../../utils/effectiveGoalActivities';
import { getChildType } from '../../../utils/goalHelpers';
import { flattenGoalTree } from '../../../utils/goalNodeModel';
import GoalPickerModal from '../../goals/GoalPicker';

const canHoldGoals = (goal) => Boolean(getChildType(goal?.type));

/**
 * Goals associated with an activity, by the server's rule (utils/effectiveGoalActivities.js): those
 * linking it or a group above it, and children inheriting from them. Not their ancestors: the picker
 * offers where a goal about the activity belongs, not everything the activity rolls up to.
 */
export function goalIdsForActivity(tree, activity, activityGroups = []) {
    if (!tree || !activity) return [];
    const byActivity = effectiveGoalIdsByActivity({
        goals: goalRecordsFromTree(tree),
        groups: activityGroups,
        activities: [{ id: activity.id, group_id: activity.group_id ?? null }],
        activityIds: [activity.id],
        includeAncestors: false,
    });
    return byActivity[String(activity.id)] || [];
}

/**
 * The first step of a goal set from a chart: which goal it goes under. Starts on the chart's goal
 * when it could hold one, else the root. Goals at the lowest level can't be picked. For a target on
 * an activity it starts on the goals associated with that activity, with a checkbox for the rest;
 * if none of those could hold the new goal, it starts on them all.
 *
 * @param {{ tree: any, activity?: { id: string, name: string, group_id?: string } | null, initialGoalId?: string | null,
 *   onPick: (goalId: string) => void, onCancel: () => void }} props
 */
export default function GoalParentPicker({ tree, activity = null, initialGoalId = null, onPick, onCancel }) {
    // The modal closes after any confirm, so a close after a pick isn't a cancel.
    const picked = useRef(false);
    const goals = useMemo(() => flattenGoalTree(tree, { includeRoot: true }), [tree]);
    const { activityGroups } = useActivityGroups(tree?.id, { enabled: Boolean(activity) });
    const scopeGoalIds = useMemo(
        () => (activity ? goalIdsForActivity(tree, activity, activityGroups) : []),
        [activity, activityGroups, tree],
    );
    const { selectedGoalIds, startScoped } = useMemo(() => {
        const usable = (goal) => goal && canHoldGoals(goal) && !goal.completed;
        const scoped = goals.filter((goal) => scopeGoalIds.includes(goal.id) && usable(goal));
        const candidates = scoped.length ? scoped : goals.filter(usable);
        const start = candidates.find((goal) => goal.id === initialGoalId) || candidates[0];
        return { selectedGoalIds: start ? [start.id] : [], startScoped: scoped.length > 0 };
    }, [goals, initialGoalId, scopeGoalIds]);

    return (
        <GoalPickerModal
            variant="single"
            isOpen
            title="Which goal should this go under?"
            goals={goals}
            selectedGoalIds={selectedGoalIds}
            searchPlaceholder="Search goals..."
            emptyState="No goals available."
            initialHideCompletedGoals
            scopeGoalIds={scopeGoalIds}
            scopeLabel={scopeGoalIds.length ? activity.name : ''}
            scopeControlLabel={scopeGoalIds.length ? `Only goals associated with ${activity.name}` : ''}
            initialScopeEnabled={startScoped}
            getGoalDisabledReason={(goal) => (canHoldGoals(goal) ? null : 'Goals at this level can’t have sub-goals')}
            confirmLabel="Next"
            onConfirm={([goalId]) => {
                if (!goalId) throw new Error('Choose a goal to put this under.');
                picked.current = true;
                onPick(goalId);
            }}
            onClose={() => {
                if (!picked.current) onCancel();
            }}
        />
    );
}
