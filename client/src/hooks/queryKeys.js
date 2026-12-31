export const queryKeys = {
    aiConnections: () => ['ai-agent', 'connections'],
    aiContext: (rootId) => ['ai-agent', 'context', rootId],
    aiTasks: (rootId = null) => ['ai-agent', 'tasks', rootId],
    aiTaskProposals: (taskId) => ['ai-agent', 'task-proposals', taskId],
    aiRuns: (rootId = null) => ['ai-agent', 'runs', rootId],
    aiChangeCursor: (rootId) => ['ai-agent', 'changes', rootId],
    aiEmbeddedProviders: () => ['ai-agent', 'embedded-providers'],
    signedInDevices: () => ['account', 'devices'],
    billingPlan: () => ['account', 'billing-plan'],
    upcomingReminders: (userId) => ['account', 'reminders', userId],
    syncConflicts: () => ['account', 'sync-conflicts'],
    mediaToken: () => ['account', 'media-token'],
    storageConnections: () => ['storage', 'connections'],
    aiEmbeddedConversations: (rootId) => ['ai-agent', 'embedded-conversations', rootId],
    aiEmbeddedConversation: (conversationId) => ['ai-agent', 'embedded-conversation', conversationId],
    instanceGoalMutation: (rootId, instanceId) => ['instance-goal', rootId, instanceId],
    goalConditionRoot: (rootId) => ['goalCondition', rootId],
    goalSequenceRoot: (rootId) => ['goalSequence', rootId],
    goalDeletePreview: (rootId, goalId) => ['goalDeletePreview', rootId, goalId],
    goalSequence: (rootId, goalId) => ['goalSequence', rootId, goalId],
    activities: (rootId) => ['activities', rootId],
    circuitsRoot: (rootId) => ['circuits', rootId],
    circuits: (rootId, includeArchived = false) => ['circuits', rootId, { includeArchived }],
    circuit: (rootId, circuitId) => ['circuit', rootId, circuitId],
    sessionCircuitRuns: (rootId, sessionId) => ['circuit-runs', rootId, sessionId],
    calendarPeriodsRoot: (rootId) => ['calendar-periods', rootId],
    calendarPeriods: (rootId, start, end) => ['calendar-periods', rootId, { start, end }],
    programDayOptions: (rootId, date = null, timezone = null) => [
        'program-day-options', rootId, ...(date ? [{ date, timezone }] : []),
    ],
    programDayReadModelRoot: (rootId, programId = null) => programId
        ? ['program-day-read-model', rootId, programId]
        : ['program-day-read-model', rootId],
    // The calendar feed is a root-wide day read model, so every root-level read-model
    // invalidation (sessions, activities, periods, goal conditions) refreshes it too.
    programCalendarFeedRoot: (rootId) => ['program-day-read-model', rootId, 'calendar-feed'],
    programCalendarFeed: (rootId, timezone, month) => [
        'program-day-read-model', rootId, 'calendar-feed', { timezone, month },
    ],
    programDayReadModel: (rootId, programId, timezone, rangeStart, rangeEnd, detailDate = null) => [
        'program-day-read-model', rootId, programId,
        { timezone, rangeStart, rangeEnd, detailDate },
    ],
    // Dated session plans. Creating or deleting a session changes their executed state,
    // so session mutations invalidate the root key.
    programSessionPlansRoot: (rootId, programId = null) => programId
        ? ['program-session-plans', rootId, programId]
        : ['program-session-plans', rootId],
    programPlanOccurrences: (rootId, programId, timezone = null) => [
        'program-session-plans', rootId, programId, 'occurrences', ...(timezone ? [{ timezone }] : []),
    ],
    programDayPlans: (rootId, programId, dayId, date, timezone = 'UTC') => [
        'program-session-plans', rootId, programId, 'day', dayId, date, { timezone },
    ],
    sessionPlanCandidates: (rootId, templateId, date) => [
        'program-session-plans', rootId, 'candidates', templateId, date,
    ],
    analyticsSummary: (rootId, limit = 50) => ['analytics-summary', rootId, limit],
    analyticsSessions: (rootId, limit = 50) => ['analytics-sessions', rootId, limit],
    activityHistory: (rootId, activityDefinitionId, excludeSessionId = null, limit = 10) => [
        'activity-history',
        rootId,
        activityDefinitionId,
        excludeSessionId,
        limit,
    ],
    activityHistoryRoot: (rootId) => ['activity-history', rootId],
    activityInstantiationSummary: (rootId) => ['activity-instantiation-summary', rootId],
    activityGroups: (rootId) => ['activity-groups', rootId],
    fractalMetrics: (rootId) => ['fractal-metrics', rootId],
    featureFlags: () => ['feature-flags'],
    onboarding: (userId, rootId = null) => ['onboarding', userId, rootId],
    onboardingRoot: () => ['onboarding'],
    analyticsViews: (rootId) => ['analytics-views', rootId],
    analyticsCatalog: () => ['analytics-engine', 'catalog'],
    analyticsQueryProfiles: () => ['analytics-engine', 'query-profiles'],
    analyticsQueryRun: (querySpec) => ['analytics-engine', 'query-run', querySpec],
    dashboards: (rootId) => ['analytics-views', rootId],
    pageSurfaces: (rootId, page = 'goals') => ['page-surfaces', rootId, page],
    rootGoal: (rootId) => ['root-goal', rootId],
    fractalTree: (rootId) => ['fractalTree', rootId],
    fractals: (userId = null) => userId ? ['fractals', userId] : ['fractals'],
    goalActivities: (rootId, goalId) => ['goalActivities', rootId, goalId],
    goalActivitiesRoot: (rootId) => ['goalActivities', rootId],
    // Under goalActivities so every catalog invalidation refreshes it too.
    goalOneOffActivities: (rootId, goalId) => ['goalActivities', rootId, goalId, 'one-off'],
    goalActivityGroups: (rootId, goalId) => ['goalActivityGroups', rootId, goalId],
    goalActivityGroupsRoot: (rootId) => ['goalActivityGroups', rootId],
    goalInstanceLinkedActivities: (rootId, goalId) => ['goalInstanceLinks', rootId, goalId],
    goalInstanceLinksRoot: (rootId) => ['goalInstanceLinks', rootId],
    goalLevels: (rootId, userId = null) => userId ? ['goalLevels', rootId, userId] : ['goalLevels', rootId],
    // Share the timeline invalidation root: both are projections of the same evidence.
    goalActivityHeatmap: (rootId, goalId, includeChildren, timezone, date = null, calendarDate = null) => [
        'goalTimeline', rootId, goalId, 'heatmap', includeChildren, timezone, date, calendarDate,
    ],
    goalTimelinePages: (rootId, goalId, includeChildren, timezone, metric, date, calendarDate) => [
        'goalTimeline', rootId, goalId, 'pages', includeChildren, timezone, metric, date, calendarDate,
    ],
    goalTimelineRoot: (rootId, goalId) => ['goalTimeline', rootId, goalId],
    goalTimelinesRoot: (rootId) => ['goalTimeline', rootId],
    goalAnalytics: (rootId, options = undefined) => options ? ['goal-analytics', rootId, options] : ['goal-analytics', rootId],
    // Derived condition reads; every write that can change evidence or a condition invalidates the root.
    goalChartsRoot: (rootId) => ['goalCharts', rootId],
    goalCharts: (rootId, goalId) => ['goalCharts', rootId, 'goal', goalId],
    goalChartEvidence: (rootId, activityId) => ['goalCharts', rootId, 'evidence', activityId],
    analyticsViewGoals: (rootId, dashboardId) => ['goalCharts', rootId, 'view', dashboardId],
    goalConditionLines: (rootId, activityId) => ['goalCondition', rootId, 'activity', activityId],
    goalConditionProgress: (rootId, goalIds) => ['goalCondition', rootId, 'progress', [...goalIds].sort().join(',')],
    goalConditionEvidence: (rootId, goalId, since = 'active', activityId = null) => [
        'goalCondition', rootId, 'evidence', goalId, since, activityId,
    ],
    goalConditionPreview: (rootId, goalId, payload) => ['goalCondition', rootId, 'preview', goalId, payload],
    goalMetrics: (goalId) => ['goalMetrics', goalId],
    goalMetricsRoot: () => ['goalMetrics'],
    eligibleMoveParents: (rootId, goalId) => ['goals', rootId, 'eligibleMoveParents', goalId],
    goals: (rootId) => ['goals', rootId],
    goalsForSelection: (rootId) => ['goalsForSelection', rootId],
    goalsTree: (rootId) => ['goals-tree', rootId],
    logsRoot: (rootId) => ['logs', rootId],
    logs: (rootId, page = 1, pageSize = 50, eventType = 'all', startDate = '', endDate = '', timezone = '') => [
        'logs',
        rootId,
        page,
        pageSize,
        eventType,
        startDate,
        endDate,
        timezone,
    ],
    landingExamples: () => ['public', 'landing-examples'],
    // Under logsRoot, so clearing the logs refreshes the activity chart too.
    logsActivity: (rootId, { startDate = '', endDate = '', timezone = '', eventType = 'all' } = {}) => [
        'logs', rootId, 'activity', startDate, endDate, timezone, eventType,
    ],
    logsInfinite: (rootId, pageSize = 50) => ['logs', rootId, 'infinite', pageSize],
    program: (rootId, programId, timezone = null) => timezone
        ? ['program', rootId, programId, { timezone }]
        : ['program', rootId, programId],
    programs: (rootId, timezone = null) => timezone
        ? ['programs', rootId, { timezone }]
        : ['programs', rootId],
    programCalendar: (rootId, timezone = null, rangeStart = null, rangeEnd = null) => [
        'program-calendar', rootId, { timezone, rangeStart, rangeEnd },
    ],
    programCalendarRoot: (rootId) => ['program-calendar', rootId],
    programMetricsRoot: (rootId) => ['program-metrics', rootId],
    programMetrics: (rootId, programId, timezone, rangeStart = null, rangeEnd = null, dates = null) => [
        'program-metrics', rootId, programId, { timezone, rangeStart, rangeEnd, dates },
    ],
    session: (rootId, sessionId) => ['session', rootId, sessionId],
    sessionRoot: (rootId) => ['session', rootId],
    sessionActivities: (rootId, sessionId) => ['session-activities', rootId, sessionId],
    sessionActivitiesRoot: (rootId) => ['session-activities', rootId],
    sessionGoalsView: (rootId, sessionId) => ['session-goals-view', rootId, sessionId],
    sessionGoalsViewRoot: (rootId) => ['session-goals-view', rootId],
    sessionGoalScopePreview: (rootId, templateId, programDayId = null) => [
        'session-goal-scope-preview', rootId, templateId, programDayId,
    ],
    sessionNotes: (rootId, sessionId) => ['session-notes', rootId, sessionId],
    sessionNotesRoot: (rootId) => ['session-notes', rootId],
    sessionTemplates: (rootId) => ['session-templates', rootId],
    previousSessionNotes: (rootId, sessionId) => ['previous-session-notes', rootId, sessionId],
    // Under the session's notes key, so post-sync refreshes of session notes include it.
    sessionCarriedNotes: (rootId, sessionId) => ['session-notes', rootId, sessionId, 'carried'],
    sessions: (rootId) => ['sessions', rootId],
    activeSessionRoot: () => ['sessions', 'active'],
    activeSession: (userId, rootId) => ['sessions', 'active', userId, rootId],
    sessionsAll: (rootId) => ['sessions', rootId, 'all'],
    sessionsEvidenceGoalsRoot: (rootId) => ['sessions', rootId, 'evidence-goals'],
    sessionsEvidenceGoals: (rootId, days) => ['sessions', rootId, 'evidence-goals', days],
    sessionsFlowtreeMetricsRoot: (rootId) => ['sessions', rootId, 'flowtree-metrics'],
    // Under ['sessions', rootId] so every session write refreshes the FlowTree's time split.
    goalTimeStatsRoot: (rootId) => ['sessions', rootId, 'goal-time-stats'],
    goalTimeStats: (rootId, days) => ['sessions', rootId, 'goal-time-stats', days],
    sessionsFlowtreeMetrics: (rootId, goalIds = [], days, includeTimeline = false) => (
        includeTimeline
            ? ['sessions', rootId, 'flowtree-metrics', goalIds, days, 'timeline']
            : ['sessions', rootId, 'flowtree-metrics', goalIds, days]
    ),
    sessionsSearch: (rootId, filters = {}) => ['sessions', rootId, 'search', filters],
    sessionsHeatmap: (rootId, filters = {}) => ['sessions', rootId, 'heatmap', filters],
    sessionsPaginated: (rootId) => ['sessions', rootId, 'paginated'],
    recentQuickSessions: (rootId) => ['sessions', rootId, 'recent-quick'],
    goalNotes: (rootId, goalId, filters = {}) => ['goal-notes', rootId, goalId, filters],
    goalNotesRoot: (rootId) => ['goal-notes', rootId],
    allNotes: (rootId, filters = {}) => ['all-notes', rootId, filters],
    allNotesRoot: (rootId) => ['all-notes', rootId],
    // Under the all-notes root so every note mutation refreshes the heatmap too.
    notesHeatmap: (rootId, filters = {}) => ['all-notes', rootId, 'heatmap', filters],
    // How many notes deleting a session, goal or activity would take; refreshed by every note mutation.
    ownedNoteCount: (rootId, target = {}) => ['all-notes', rootId, 'owned-count', target],
    noteFilters: (rootId) => ['note-filters', rootId],
    goalAttachments: (rootId, goalId) => ['goal-attachments', rootId, goalId],
    instagramOembed: (permalink) => ['instagram-oembed', permalink],
    progressRoot: () => ['progress'],
    progressComparison: (instanceId) => ['progress', 'comparison', instanceId],
    sessionProgressSummary: (sessionId) => ['progress', 'session', sessionId],
    activityTagCatalog: (rootId) => ['activity-tag-catalog', rootId],
    activityProgressTimelineRoot: (rootId, activityId) => [
        'activity-progress-timeline', rootId, activityId,
    ],
    activityProgressTimeline: (rootId, activityId, instanceId = null) => [
        'activity-progress-timeline', rootId, activityId, instanceId,
    ],
};
