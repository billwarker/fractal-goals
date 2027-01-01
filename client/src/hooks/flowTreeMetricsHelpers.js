const toId = (value) => (value == null ? null : String(value));
export const ACTIVE_GOAL_WINDOW_DAYS = 7;
export const MIN_ACTIVE_GOAL_WINDOW_DAYS = 1;
export const MAX_ACTIVE_GOAL_WINDOW_DAYS = 90;

export const normalizeActiveGoalWindowDays = (value, fallback = ACTIVE_GOAL_WINDOW_DAYS) => {
    const numeric = Number.parseInt(value, 10);
    const fallbackNumeric = Number.parseInt(fallback, 10);
    const safeFallback = Number.isFinite(fallbackNumeric) ? fallbackNumeric : ACTIVE_GOAL_WINDOW_DAYS;
    if (!Number.isFinite(numeric)) {
        return Math.max(MIN_ACTIVE_GOAL_WINDOW_DAYS, Math.min(safeFallback, MAX_ACTIVE_GOAL_WINDOW_DAYS));
    }
    return Math.max(MIN_ACTIVE_GOAL_WINDOW_DAYS, Math.min(numeric, MAX_ACTIVE_GOAL_WINDOW_DAYS));
};

export const getActiveGoalWindowDaysFromSettings = (settings) => (
    normalizeActiveGoalWindowDays(settings?.active_goal_window_days)
);

export const getRecentActivityCutoff = (now = new Date(), windowDays = ACTIVE_GOAL_WINDOW_DAYS) => {
    const safeDays = normalizeActiveGoalWindowDays(windowDays);
    return new Date(now.getTime() - safeDays * 24 * 60 * 60 * 1000);
};

export const getCompletedActivityInstanceDate = (instance) => {
    const timestamp = instance?.time_stop
        || instance?.completed_at
        || instance?.updated_at
        || instance?.created_at
        || null;
    if (!timestamp) return null;

    const completedAt = new Date(timestamp);
    return Number.isNaN(completedAt.getTime()) ? null : completedAt;
};

export const isRecentCompletedActivityInstance = (instance, now = new Date()) => {
    if (!instance?.completed) return false;

    const completedAt = getCompletedActivityInstanceDate(instance);
    if (!completedAt) return false;

    return completedAt >= getRecentActivityCutoff(now);
};

export const deriveEvidenceGoalIds = (sessions = [], activities = [], activityGroups = [], now = new Date()) => {
    const safeSessions = Array.isArray(sessions) ? sessions : [];
    const safeActivities = Array.isArray(activities) ? activities : [];
    const safeActivityGroups = Array.isArray(activityGroups) ? activityGroups : [];

    const goalsByActivityId = new Map();
    const groupIdByActivityId = new Map();

    safeActivities.forEach((activity) => {
        const activityId = toId(activity?.id);
        if (!activityId) return;

        const associatedGoalIds = Array.isArray(activity?.associated_goal_ids)
            ? activity.associated_goal_ids.map((goalId) => toId(goalId)).filter(Boolean)
            : [];
        goalsByActivityId.set(activityId, associatedGoalIds);

        if (activity?.group_id) {
            groupIdByActivityId.set(activityId, toId(activity.group_id));
        }
    });

    const goalsByGroupId = new Map();
    safeActivityGroups.forEach((group) => {
        const groupId = toId(group?.id);
        if (!groupId) return;

        const associatedGoalIds = Array.isArray(group?.associated_goal_ids)
            ? group.associated_goal_ids.map((goalId) => toId(goalId)).filter(Boolean)
            : [];
        goalsByGroupId.set(groupId, associatedGoalIds);
    });

    const evidenceGoalIds = new Set();

    safeSessions.forEach((session) => {
        const instances = Array.isArray(session.activity_instances) ? session.activity_instances : [];

        instances.forEach((instance) => {
            if (!isRecentCompletedActivityInstance(instance, now)) return;
            const activityDefinitionId = toId(instance?.activity_definition_id);
            if (!activityDefinitionId) return;

            const directGoalIds = goalsByActivityId.get(activityDefinitionId) || [];
            directGoalIds.forEach((goalId) => {
                evidenceGoalIds.add(goalId);
            });

            const groupId = groupIdByActivityId.get(activityDefinitionId);
            if (groupId) {
                const groupGoalIds = goalsByGroupId.get(groupId) || [];
                groupGoalIds.forEach((goalId) => {
                    evidenceGoalIds.add(goalId);
                });
            }
        });
    });

    return evidenceGoalIds;
};

const goalSuppressesActiveEvidence = (goal) => Boolean(
    goal?.paused
    || goal?.attributes?.paused
);

export const getActiveLineageIds = (evidenceGoalIds, parentById, nodeById = new Map()) => {
    const activeNodeIds = new Set();

    evidenceGoalIds.forEach((goalId) => {
        let current = goalId;
        while (current) {
            const node = nodeById?.get ? nodeById.get(current) : null;
            if (goalSuppressesActiveEvidence(node)) {
                break;
            }
            activeNodeIds.add(current);
            current = parentById.get(current) || null;
        }
    });

    return activeNodeIds;
};

export const getInactiveNodeIds = (nodeById, childrenById, evidenceGoalIds) => {
    const memo = new Map();

    const hasEvidenceInSubtree = (nodeId) => {
        if (memo.has(nodeId)) return memo.get(nodeId);

        if (evidenceGoalIds.has(nodeId)) {
            memo.set(nodeId, true);
            return true;
        }

        const childIds = childrenById.get(nodeId) || [];
        const found = childIds.some((childId) => hasEvidenceInSubtree(childId));
        memo.set(nodeId, found);
        return found;
    };

    const inactiveNodeIds = new Set();
    nodeById.forEach((_, nodeId) => {
        if (!hasEvidenceInSubtree(nodeId)) {
            inactiveNodeIds.add(nodeId);
        }
    });

    return inactiveNodeIds;
};
