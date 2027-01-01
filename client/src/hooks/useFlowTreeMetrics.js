import { useMemo } from 'react';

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

    // 1. Map Activity ID -> Goal IDs
    const goalsByActivityId = new Map();
    // Also track which group an activity belongs to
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

    // 2. Map Activity Group ID -> Goal IDs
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

    // 3. Process recent completed activity instances and map them to associated goals.
    safeSessions.forEach((session) => {
        const instances = Array.isArray(session.activity_instances) ? session.activity_instances : [];

        instances.forEach((instance) => {
            if (!isRecentCompletedActivityInstance(instance, now)) return;
            const activityDefinitionId = toId(instance?.activity_definition_id);
            if (!activityDefinitionId) return;

            // Direct activity evidence
            const directGoalIds = goalsByActivityId.get(activityDefinitionId) || [];
            directGoalIds.forEach((goalId) => {
                evidenceGoalIds.add(goalId);
            });

            // Group-based evidence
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

export const deriveGraphMetrics = (
    rawNodes,
    visibleNodeIds,
    activeLineageIds,
    inactiveNodeIds,
    sessions,
    activities,
    activityGroups,
    programs
) => {
    const safeSessions = Array.isArray(sessions) ? sessions : [];
    const safeActivities = Array.isArray(activities) ? activities : [];
    const safeActivityGroups = Array.isArray(activityGroups) ? activityGroups : [];
    const safePrograms = Array.isArray(programs) ? programs : [];

    // ROW 1: Goals
    const totalGoals = rawNodes.length;
    const completedGoals = rawNodes.filter((n) => n.data.completed).length;
    const pctCompleted = totalGoals > 0 ? Math.round((completedGoals / totalGoals) * 100) : 0;
    const smartGoals = rawNodes.filter((n) => n.data.isSmart).length;
    const pctSmart = totalGoals > 0 ? Math.round((smartGoals / totalGoals) * 100) : 0;

    const goalsByActivityId = new Map();
    const groupIdByActivityId = new Map();
    safeActivities.forEach((a) => {
        const id = toId(a.id);
        goalsByActivityId.set(id, Array.isArray(a.associated_goal_ids) ? a.associated_goal_ids.map(toId) : []);
        if (a.group_id) groupIdByActivityId.set(id, toId(a.group_id));
    });

    const goalsByGroupId = new Map();
    safeActivityGroups.forEach((g) => {
        goalsByGroupId.set(toId(g.id), Array.isArray(g.associated_goal_ids) ? g.associated_goal_ids.map(toId) : []);
    });

    const instanceMapsToVisible = (instance) => {
        const defId = toId(instance?.activity_definition_id);
        if (!defId) return false;

        const directGoals = goalsByActivityId.get(defId) || [];
        if (directGoals.some((gId) => visibleNodeIds.has(gId))) return true;

        const groupId = groupIdByActivityId.get(defId);
        if (groupId) {
            const groupGoals = goalsByGroupId.get(groupId) || [];
            if (groupGoals.some((gId) => visibleNodeIds.has(gId))) return true;
        }
        return false;
    };

    const sessionMapsToVisible = (session) => {
        if (!session) return false;

        const instances = Array.isArray(session.activity_instances) ? session.activity_instances : [];
        if (instances.some((inst) => instanceMapsToVisible(inst))) return true;

        const sessionGoals = Array.isArray(session.session_goals) ? session.session_goals : [];
        if (sessionGoals.some((g) => visibleNodeIds.has(toId(g.id)))) return true;

        return false;
    };

    let associatedActivitiesCount = 0;
    safeActivities.forEach((a) => {
        const id = toId(a.id);
        const directGoals = goalsByActivityId.get(id) || [];
        if (directGoals.some((gId) => visibleNodeIds.has(gId))) {
            associatedActivitiesCount += 1;
            return;
        }
        const groupId = groupIdByActivityId.get(id);
        if (groupId) {
            const groupGoals = goalsByGroupId.get(groupId) || [];
            if (groupGoals.some((gId) => visibleNodeIds.has(gId))) {
                associatedActivitiesCount += 1;
            }
        }
    });

    let completedSessionsCount = 0;
    let completedInstancesCount = 0;
    let totalSessionDuration = 0;
    let totalInstanceDuration = 0;

    const now = new Date();
    const sevenDaysAgo = getRecentActivityCutoff(now);

    let recentSessionsCount = 0;
    let recentInstancesCount = 0;
    let recentSessionDuration = 0;

    let programSessionsCount = 0;
    let recentProgramSessionsCount = 0;

    safeSessions.forEach((session) => {
        if (!session) return;

        // Evaluate activity instances independently of session completion
        const instances = Array.isArray(session.activity_instances) ? session.activity_instances : [];
        instances.forEach((inst) => {
            if (!inst.completed) return;
            if (!instanceMapsToVisible(inst)) return;

            completedInstancesCount += 1;
            totalInstanceDuration += (inst.duration_seconds || 0);

            if (isRecentCompletedActivityInstance(inst, now)) {
                recentInstancesCount += 1;
            }
        });

        // Now evaluate session-level metrics
        if (!session.completed) return;
        if (!sessionMapsToVisible(session)) return;

        completedSessionsCount += 1;
        totalSessionDuration += (session.total_duration_seconds || 0);

        const sessionEnd = new Date(session.session_end || session.completed_at || session.created_at);
        const isRecent = sessionEnd >= sevenDaysAgo;

        if (isRecent) {
            recentSessionsCount += 1;
            recentSessionDuration += (session.total_duration_seconds || 0);
        }

        if (session.program_day_id) {
            programSessionsCount += 1;
            if (isRecent) recentProgramSessionsCount += 1;
        }
    });

    const activeVisibleNodesCount = Array.from(visibleNodeIds).filter((id) => activeLineageIds.has(id)).length;
    const inactiveVisibleNodesCount = Array.from(visibleNodeIds).filter((id) => inactiveNodeIds.has(id)).length;

    const recentCompletedGoalsCount = rawNodes.filter((n) => {
        if (!n.data.completed || !n.data.completed_at) return false;
        return new Date(n.data.completed_at) >= sevenDaysAgo;
    }).length;

    const activeProgramGoalIds = new Set();
    safePrograms.forEach((prog) => {
        if (!prog.is_active) return;
        const pGoals = Array.isArray(prog.goal_ids) ? prog.goal_ids : [];
        pGoals.forEach((id) => activeProgramGoalIds.add(toId(id)));
    });

    const goalsInActiveProgramCount = rawNodes.filter((n) => activeProgramGoalIds.has(n.id) && visibleNodeIds.has(n.id)).length;
    const programFocusEfficiency = recentSessionsCount > 0
        ? Math.round((recentProgramSessionsCount / recentSessionsCount) * 100)
        : 0;

    const formatDuration = (seconds) => {
        if (!seconds) return '0h';
        const h = Math.floor(seconds / 3600);
        const m = Math.floor((seconds % 3600) / 60);
        if (h > 0) return `${h}h ${m}m`;
        return `${m}m`;
    };

    return {
        row1: {
            totalGoals,
            completedGoals,
            pctCompleted,
            smartGoals,
            pctSmart
        },
        row2: {
            completedSessionsCount,
            associatedActivitiesCount,
            completedInstancesCount,
            totalSessionDuration: formatDuration(totalSessionDuration),
            totalInstanceDuration: formatDuration(totalInstanceDuration)
        },
        row3: {
            activeVisibleNodesCount,
            inactiveVisibleNodesCount
        },
        row4: {
            recentSessionsCount,
            recentInstancesCount,
            recentSessionDuration: formatDuration(recentSessionDuration),
            recentCompletedGoalsCount
        },
        row5: {
            goalsInActiveProgramCount,
            programSessionsCount,
            programFocusEfficiency
        }
    };
};

export const getDefaultFlowTreeSessionMetricsSummary = (windowDays = ACTIVE_GOAL_WINDOW_DAYS) => ({
    window_days: windowDays,
    completed_sessions_count: 0,
    completed_instances_count: 0,
    total_session_duration_seconds: 0,
    total_instance_duration_seconds: 0,
    recent_sessions_count: 0,
    recent_instances_count: 0,
    recent_session_duration_seconds: 0,
    program_sessions_count: 0,
    recent_program_sessions_count: 0,
});

export const countVisibleBranchLeaves = (visibleNodeIds, childrenById) => {
    if (!visibleNodeIds || visibleNodeIds.size === 0) {
        return [];
    }
    const leafIds = [];
    visibleNodeIds.forEach((nodeId) => {
        const childIds = childrenById?.get(nodeId) || [];
        const hasVisibleChild = childIds.some((childId) => visibleNodeIds.has(childId));
        if (!hasVisibleChild) {
            leafIds.push(nodeId);
        }
    });
    return leafIds;
};

export const buildGraphMetricsFromSummary = (
    rawNodes,
    visibleNodeIds,
    activeLineageIds,
    inactiveNodeIds,
    activities,
    activityGroups,
    programs,
    sessionMetricsSummary = getDefaultFlowTreeSessionMetricsSummary(),
    childrenById = new Map(),
    windowDaysOverride = null,
    referenceTimeMs = null
) => {
    const safeActivities = Array.isArray(activities) ? activities : [];
    const safeActivityGroups = Array.isArray(activityGroups) ? activityGroups : [];
    const safePrograms = Array.isArray(programs) ? programs : [];
    const effectiveScopeIds = visibleNodeIds instanceof Set
        ? visibleNodeIds
        : new Set(rawNodes.map((n) => n.id));
    const summary = {
        ...getDefaultFlowTreeSessionMetricsSummary(windowDaysOverride ?? ACTIVE_GOAL_WINDOW_DAYS),
        ...(sessionMetricsSummary || {}),
    };
    const effectiveWindowDays = normalizeActiveGoalWindowDays(
        windowDaysOverride ?? summary.window_days,
        ACTIVE_GOAL_WINDOW_DAYS
    );

    const scopedNodes = rawNodes.filter((n) => effectiveScopeIds.has(n.id));
    const totalGoals = scopedNodes.length;
    const completedGoals = scopedNodes.filter((n) => n.data.completed).length;
    const pctCompleted = totalGoals > 0 ? Math.round((completedGoals / totalGoals) * 100) : 0;
    const smartGoals = scopedNodes.filter((n) => n.data.isSmart).length;
    const pctSmart = totalGoals > 0 ? Math.round((smartGoals / totalGoals) * 100) : 0;

    const goalsByActivityId = new Map();
    const groupIdByActivityId = new Map();
    safeActivities.forEach((activity) => {
        const activityId = toId(activity?.id);
        if (!activityId) return;
        goalsByActivityId.set(
            activityId,
            Array.isArray(activity?.associated_goal_ids) ? activity.associated_goal_ids.map(toId) : []
        );
        if (activity?.group_id) {
            groupIdByActivityId.set(activityId, toId(activity.group_id));
        }
    });

    const goalsByGroupId = new Map();
    safeActivityGroups.forEach((group) => {
        const groupId = toId(group?.id);
        if (!groupId) return;
        goalsByGroupId.set(
            groupId,
            Array.isArray(group?.associated_goal_ids) ? group.associated_goal_ids.map(toId) : []
        );
    });
    // Also include goal-side multi-group links (`associated_activity_group_ids`).
    scopedNodes.forEach((node) => {
        const goal = node?.data?.goal;
        const groupIds = goal?.attributes?.associated_activity_group_ids
            || goal?.associated_activity_group_ids
            || [];
        if (!Array.isArray(groupIds)) return;
        groupIds.forEach((rawGroupId) => {
            const groupId = toId(rawGroupId);
            if (!groupId) return;
            const existing = goalsByGroupId.get(groupId) || [];
            if (!existing.includes(node.id)) {
                goalsByGroupId.set(groupId, [...existing, node.id]);
            }
        });
    });

    const branchLeafIds = countVisibleBranchLeaves(effectiveScopeIds, childrenById);
    const activeBranchesCount = branchLeafIds.filter((id) => activeLineageIds.has(id)).length;
    const inactiveBranchesCount = branchLeafIds.length - activeBranchesCount;

    const now = referenceTimeMs != null ? new Date(referenceTimeMs) : new Date();
    const windowCutoff = getRecentActivityCutoff(now, effectiveWindowDays);
    const recentCompletedGoalsCount = scopedNodes.filter((node) => {
        if (!node.data.completed || !node.data.completed_at) return false;
        const completedAt = new Date(node.data.completed_at);
        return !Number.isNaN(completedAt.getTime())
            && completedAt >= windowCutoff
            && completedAt <= now;
    }).length;

    // Expand active program goals to include their descendants so alignment counts match program scope.
    const activeProgramGoalIds = new Set();
    const addWithDescendants = (goalId) => {
        const stack = [goalId];
        while (stack.length > 0) {
            const current = stack.pop();
            if (!current || activeProgramGoalIds.has(current)) continue;
            activeProgramGoalIds.add(current);
            const children = childrenById?.get(current) || [];
            children.forEach((childId) => {
                if (!activeProgramGoalIds.has(childId)) stack.push(childId);
            });
        }
    };
    safePrograms.forEach((prog) => {
        if (!prog.is_active) return;
        const programGoalIds = Array.isArray(prog.goal_ids) ? prog.goal_ids : [];
        programGoalIds.forEach((id) => addWithDescendants(toId(id)));
    });

    const goalsInActiveProgramCount = scopedNodes.filter((node) => (
        activeProgramGoalIds.has(node.id)
    )).length;

    const formatDuration = (seconds) => {
        if (!seconds || seconds <= 0) return '0h';
        if (seconds < 60) return '<1m';
        const hours = Math.floor(seconds / 3600);
        const minutes = Math.floor((seconds % 3600) / 60);
        if (hours > 0) return `${hours}h ${minutes}m`;
        return `${minutes}m`;
    };

    let associatedActivitiesCount = 0;
    safeActivities.forEach((activity) => {
        const activityId = toId(activity?.id);
        if (!activityId) return;

        const directGoalIds = goalsByActivityId.get(activityId) || [];
        if (directGoalIds.some((goalId) => effectiveScopeIds.has(goalId))) {
            associatedActivitiesCount += 1;
            return;
        }

        const groupId = groupIdByActivityId.get(activityId);
        if (!groupId) return;

        const groupGoalIds = goalsByGroupId.get(groupId) || [];
        if (groupGoalIds.some((goalId) => effectiveScopeIds.has(goalId))) {
            associatedActivitiesCount += 1;
        }
    });

    const programFocusEfficiency = summary.recent_sessions_count > 0
        ? Math.round((summary.recent_program_sessions_count / summary.recent_sessions_count) * 100)
        : 0;

    return {
        windowDays: effectiveWindowDays,
        row1: {
            totalGoals,
            completedGoals,
            pctCompleted,
            smartGoals,
            pctSmart,
        },
        row2: {
            completedSessionsCount: summary.completed_sessions_count,
            associatedActivitiesCount,
            completedInstancesCount: summary.completed_instances_count,
            totalSessionDuration: formatDuration(summary.total_session_duration_seconds),
            totalInstanceDuration: formatDuration(summary.total_instance_duration_seconds),
        },
        row3: {
            activeBranchesCount,
            inactiveBranchesCount,
        },
        row4: {
            recentSessionsCount: summary.recent_sessions_count,
            recentInstancesCount: summary.recent_instances_count,
            recentSessionDuration: formatDuration(summary.recent_session_duration_seconds),
            recentCompletedGoalsCount,
        },
        row5: {
            goalsInActiveProgramCount,
            programSessionsCount: summary.program_sessions_count,
            programFocusEfficiency,
        },
    };
};

export function useFlowTreeMetrics(props) {
    const {
        rawNodes,
        visibleNodeIds,
        treeMaps,
        sessions,
        activities,
        activityGroups,
        programs
    } = props;

    return useMemo(() => {
        if (!treeMaps || !visibleNodeIds || !rawNodes) {
            return {
                evidenceGoalIds: new Set(),
                hasAnyEvidence: false,
                activeLineageIds: new Set(),
                inactiveNodeIds: new Set(),
                metrics: null
            };
        }

        const evidenceGoalIds = deriveEvidenceGoalIds(sessions, activities, activityGroups);
        const hasAnyEvidence = evidenceGoalIds.size > 0;

        const activeLineageIds = getActiveLineageIds(evidenceGoalIds, treeMaps.parentById, treeMaps.nodeById);
        const inactiveNodeIds = getInactiveNodeIds(treeMaps.nodeById, treeMaps.childrenById, evidenceGoalIds);

        const metrics = deriveGraphMetrics(
            rawNodes,
            visibleNodeIds,
            activeLineageIds,
            inactiveNodeIds,
            sessions,
            activities,
            activityGroups,
            programs
        );

        return {
            evidenceGoalIds,
            hasAnyEvidence,
            activeLineageIds,
            inactiveNodeIds,
            metrics
        };
    }, [
        rawNodes,
        visibleNodeIds,
        treeMaps,
        sessions,
        activities,
        activityGroups,
        programs
    ]);
}
