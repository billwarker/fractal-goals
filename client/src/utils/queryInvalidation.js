export function invalidateQueryKeys(queryClient, queryKeys, options = {}) {
    queryKeys
        .filter(Boolean)
        .forEach((queryKey) => {
            queryClient.invalidateQueries({ queryKey, ...options });
        });
}

export function invalidateSessionLists(queryClient, rootId, queryKeys, options = {}) {
    invalidateQueryKeys(queryClient, [
        queryKeys.goalTimelinesRoot(rootId),
        queryKeys.goalConditionRoot(rootId),
        queryKeys.activeSessionRoot(),
        queryKeys.sessions(rootId),
        queryKeys.sessionsAll(rootId),
        queryKeys.sessionsPaginated(rootId),
        queryKeys.programMetricsRoot(rootId),
        // Days-tab occurrence statuses and executed plans follow session changes.
        queryKeys.programSessionPlansRoot(rootId),
    ], options);
}

/** Read models a newly created session changes, including which dated plans are executed. */
export function invalidateAfterSessionCreated(queryClient, rootId, queryKeys) {
    invalidateQueryKeys(queryClient, [
        queryKeys.sessions(rootId),
        queryKeys.sessionsAll(rootId),
        queryKeys.sessionsPaginated(rootId),
        queryKeys.sessionsSearch(rootId),
        queryKeys.sessionsHeatmap(rootId),
        queryKeys.sessionTemplates(rootId),
    ], { refetchType: 'inactive' });
    invalidateQueryKeys(queryClient, [
        queryKeys.programMetricsRoot(rootId),
        queryKeys.programDayReadModelRoot(rootId),
        queryKeys.programDayOptions(rootId),
        queryKeys.programSessionPlansRoot(rootId),
        queryKeys.activeSessionRoot(),
    ]);
}

/**
 * Deleting a session, activity, goal or program takes the notes written on it (services/note_ownership.py):
 * every notes read model drops them. Session notes caches refetch with their sessions.
 */
export function invalidateNotesAfterDelete(queryClient, rootId, queryKeys) {
    invalidateQueryKeys(queryClient, [
        queryKeys.allNotesRoot(rootId),
        queryKeys.goalNotesRoot(rootId),
        queryKeys.sessionNotesRoot(rootId),
    ]);
}

export function invalidateOnboardingProgress(queryClient, queryKeys) {
    return queryClient.invalidateQueries({
        queryKey: queryKeys.onboardingRoot(),
        predicate: (query) => !['dismissed', 'completed'].includes(query.state.data?.status),
    });
}

/**
 * Every read model that says which activities count toward which goals. A goal's activities roll up from
 * all its descendants (services/effective_goal_activities.py), so a change on one goal or activity can
 * change any ancestor's list: invalidate the whole fractal, never one goal.
 */
export function invalidateGoalActivityReadModels(queryClient, rootId, queryKeys) {
    if (!queryClient || !rootId) return Promise.resolve();
    return Promise.all([
        queryKeys.goalActivitiesRoot(rootId),
        queryKeys.goalActivityGroupsRoot(rootId),
        queryKeys.goalInstanceLinksRoot(rootId),
        queryKeys.goalTimelinesRoot(rootId),
        queryKeys.goalConditionRoot(rootId),
        queryKeys.goalMetricsRoot(),
        queryKeys.goalAnalytics(rootId),
        queryKeys.fractalTree(rootId),
        queryKeys.sessionsEvidenceGoalsRoot(rootId),
        queryKeys.sessionsFlowtreeMetricsRoot(rootId),
        queryKeys.goalTimeStatsRoot(rootId),
        queryKeys.sessionGoalsViewRoot(rootId),
        queryKeys.programMetricsRoot(rootId),
    ].map((queryKey) => queryClient.invalidateQueries({ queryKey })));
}
