/**
 * Static doubles for FractalGoals page tests: one module stands in for each provider, query hook and
 * modal whose values the tests never vary, so each mock is one line. It must not import app code:
 *
 *   vi.mock('../../contexts/AuthContext', () => import('../../test/fractalGoals/goalsPageDoubles'));
 *
 * Its default export renders nothing, for modals the tests never open.
 */
export default function NullComponent() {
    return null;
}

export const useDebug = () => ({ debugMode: false });
export const useAuth = () => ({ user: { id: 'user-1', username: 'will' } });
export const useGoalLevels = () => ({
    getGoalColor: () => '#38bdf8',
    getGoalSecondaryColor: () => '#0f766e',
    getGoalIcon: () => 'circle',
});

export const useActivities = () => ({ activities: [], isLoading: false });
export const useActivityGroups = () => ({ activityGroups: [], isLoading: false });
export const useFlowTreeEvidence = () => ({ data: { goal_ids: [] }, isLoading: false });
export const useFlowtreeSessionMetrics = () => ({ data: null });
export const useGoalTimeStats = () => ({ data: null });
export const usePrograms = () => ({ programs: [] });
export const lazyWithRetry = () => () => null;

// Saved surface layouts on, the SQL explorer off.
export const FEATURE_FLAGS = {
    goalSurfaceConfiguration: 'goal_surface_configuration',
    analyticsSqlExplorer: 'analytics_sql_explorer',
};
export const useFeatureFlags = () => ({
    flags: { goal_surface_configuration: true, analytics_sql_explorer: false },
});
export const isFeatureEnabled = (flags, key) => flags?.[key] === true;
