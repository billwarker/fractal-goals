import React, { createContext, useContext } from 'react';
import { useLocation } from 'react-router-dom';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { globalApi } from '../utils/api';
import { queryKeys } from '../hooks/queryKeys';
import { adaptColorForTheme } from '../utils/themeColors';
import { useSupportSession } from '../support/supportSession';
import { useAuth } from './AuthContext';
import { useOptionalTheme } from './ThemeContext';

export const GoalLevelsContext = createContext();

const FALLBACK_LEVELS = [
    {
        name: 'Ultimate Goal',
        color: '#4f9cf9',
        secondary_color: '#102235',
        icon: 'twelvePointStar',
    },
    {
        name: 'Long Term Goal',
        color: '#3bc57c',
        secondary_color: '#0f271c',
        icon: 'hexagon',
    },
    {
        name: 'Mid Term Goal',
        color: '#f59f4d',
        secondary_color: '#2c1d0f',
        icon: 'diamond',
    },
    {
        name: 'Short Term Goal',
        color: '#8b6fff',
        secondary_color: '#181329',
        icon: 'triangle',
    },
    {
        name: 'Immediate Goal',
        color: '#ef6a6a',
        secondary_color: '#301515',
        icon: 'circle',
    },
    {
        name: 'Completed',
        color: '#3bc57c',
        secondary_color: '#102417',
        icon: 'check',
    },
];

const normalizeLevelName = (name) => String(name || '').replace(/([A-Z])/g, ' $1').replace(/\s+/g, ' ').trim();

const getFallbackLevelByName = (name) => {
    if (!name) return null;
    const normalized = normalizeLevelName(name);
    return FALLBACK_LEVELS.find((level) => level.name === normalized || level.name === name) || null;
};


/**
 * Resolve a goal (or goal type string) to its effective level.
 *
 * Pure function of the level list so memoized consumers can key on it.
 * @param {Array<object> | null | undefined} goalLevels
 * @param {object | string | null | undefined} goalOrType
 */
export function resolveGoalLevel(goalLevels, goalOrType) {
    if (!goalOrType || !goalLevels) return null;
    const getLevelById = (levelId) => goalLevels.find((l) => l.id === levelId) || null;
    const getLevelByName = (name) => goalLevels.find((l) => l.name === name) || getFallbackLevelByName(name);
    if (typeof goalOrType === 'string') {
        // Normalize CamelCase to space-separated for DB match: 'LongTermGoal' -> 'Long Term Goal'
        const normalized = goalOrType.replace(/([A-Z])/g, ' $1').trim();
        return getLevelByName(normalized) || getLevelByName(goalOrType);
    }
    // Prefer style data embedded on the goal, then resolve effective levels by
    // ID, level name, or canonical type. Name/type recovery is important when
    // a scoped override has replaced the base level in the effective list.
    const embeddedLevel = goalOrType.level || goalOrType.attributes?.level;
    if (embeddedLevel) return embeddedLevel;

    const levelId = goalOrType.level_id || goalOrType.attributes?.level_id;
    if (levelId) {
        const level = getLevelById(levelId);
        if (level) return level;
    }

    const levelName = goalOrType.level_name || goalOrType.attributes?.level_name;
    if (levelName) {
        const level = getLevelByName(levelName);
        if (level) return level;
    }

    const type = goalOrType.type || goalOrType.attributes?.type;
    if (type) {
        const normalized = type.replace(/([A-Z])/g, ' $1').trim();
        return getLevelByName(normalized) || getLevelByName(type);
    }
    return null;
}

const ROOT_PATH_PATTERN = /^\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:\/|$)/i;

export function getRootIdFromPath(pathname) {
    return pathname?.match(ROOT_PATH_PATTERN)?.[1] ?? null;
}

export function adjustBrightness(hex, percent) {
    hex = hex.replace('#', '');
    let r = parseInt(hex.substring(0, 2), 16);
    let g = parseInt(hex.substring(2, 4), 16);
    let b = parseInt(hex.substring(4, 6), 16);
    r = Math.min(255, Math.max(0, r + (r * percent)));
    g = Math.min(255, Math.max(0, g + (g * percent)));
    b = Math.min(255, Math.max(0, b + (b * percent)));
    const rr = Math.round(r).toString(16).padStart(2, '0');
    const gg = Math.round(g).toString(16).padStart(2, '0');
    const bb = Math.round(b).toString(16).padStart(2, '0');
    return `#${rr}${gg}${bb}`;
}

export function GoalLevelsProvider({ children, seedLevels = null, seedAppearance = null }) {
    const { isAuthenticated, user } = useAuth();
    const supportSession = useSupportSession();
    // Completed-goal colours: a seeded fractal (the landing preview) carries its owner's,
    // and a support session the viewed account's.
    const preferences = seedAppearance || (supportSession ? supportSession.target?.preferences : user?.preferences);
    const queryClient = useQueryClient();
    const userId = user?.id || null;
    // When seeded (e.g. the public landing page), use the provided levels directly
    // and skip the authenticated query, so all level-driven styling (colors, icons,
    // SMART) resolves from the published snapshot exactly like the authenticated app.
    const hasSeed = Array.isArray(seedLevels) && seedLevels.length > 0;

    // The fractal's levels carry its own colours. Read the root from the router's path
    // (/:rootId/...), not the window's, so it also resolves under the demo's /demo basename.
    const location = useLocation();
    const currentRootId = getRootIdFromPath(location.pathname);

    const {
        data: fetchedGoalLevels = [],
        isLoading: queryLoading,
        error
    } = useQuery({
        queryKey: queryKeys.goalLevels(currentRootId, userId),
        queryFn: async () => {
            const res = await globalApi.getGoalLevels(currentRootId);
            return res.data;
        },
        enabled: isAuthenticated && !!userId && !hasSeed
    });

    const goalLevels = hasSeed ? seedLevels : fetchedGoalLevels;
    const isLoading = hasSeed ? false : queryLoading;

    const updateGoalLevelMutation = useMutation({
        mutationFn: async ({ id, updates }) => {
            // Always include root_id in updates so backend creates fractal-scoped clone
            const res = await globalApi.updateGoalLevel(id, { ...updates, root_id: currentRootId });
            return res.data;
        },
        onSuccess: () => {
            queryClient.invalidateQueries({ queryKey: queryKeys.goalLevels(currentRootId, userId) });
            queryClient.invalidateQueries({ queryKey: queryKeys.fractals(userId) });
            if (currentRootId) queryClient.invalidateQueries({ queryKey: queryKeys.fractalTree(currentRootId) });
        }
    });

    const resetGoalLevelMutation = useMutation({
        mutationFn: async (id) => {
            const res = await globalApi.resetGoalLevel(id);
            return res.data;
        },
        onSuccess: () => {
            queryClient.invalidateQueries({ queryKey: queryKeys.goalLevels(currentRootId, userId) });
            queryClient.invalidateQueries({ queryKey: queryKeys.fractals(userId) });
            if (currentRootId) queryClient.invalidateQueries({ queryKey: queryKeys.fractalTree(currentRootId) });
        }
    });

    // --- Helpers for Components ---

    // Fallback dictionary just in case DB is completely empty or still loading
    const FALLBACK_COLOR = '#4caf50';

    const getLevelById = (levelId) => {
        return goalLevels.find(l => l.id === levelId) || null;
    };

    const getLevelByName = (name) => {
        if (!name) return null;
        const normalized = normalizeLevelName(name);
        return goalLevels.find(l => l.name === name || l.name === normalized) || getFallbackLevelByName(name);
    };

    // Stored colours were picked for the dark theme; the light theme gets readable variants.
    const resolvedTheme = useOptionalTheme()?.resolvedTheme ?? 'dark';

    const getStoredGoalColor = (goal) => {
        if (!goal) return FALLBACK_COLOR;

        // If we already have the level object fully populated from a join:
        if (goal.level?.color) return goal.level.color;

        // If we just have the ID:
        if (goal.level_id) {
            const lvl = getLevelById(goal.level_id);
            if (lvl?.color) return lvl.color;
        }

        if (goal.level_name) {
            const lvl = getLevelByName(goal.level_name);
            if (lvl?.color) return lvl.color;
        }

        if (goal.type) {
            const normalizedName = goal.type.replace(/([A-Z])/g, ' $1').trim();
            const lvl = getLevelByName(normalizedName) || getLevelByName(goal.type);
            if (lvl?.color) return lvl.color;
        }

        // Handle direct string passes (e.g., 'LongTermGoal' or 'Completed') from legacy components
        if (typeof goal === 'string') {
            if (goal === 'Completed') return preferences?.completed_primary_color || FALLBACK_COLOR;

            // Convert 'LongTermGoal' to 'Long Term Goal'
            const normalizedName = goal.replace(/([A-Z])/g, ' $1').trim();
            const lvl = getLevelByName(normalizedName) || getLevelByName(goal);
            if (lvl?.color) return lvl.color;
        }

        return FALLBACK_COLOR;
    };

    const getGoalColor = (goal) => adaptColorForTheme(getStoredGoalColor(goal), resolvedTheme);

    // For when components know the name (e.g. from ThemeContext legacy calls)
    const getColorByName = (name) => {
        if (name === 'Completed') {
            return adaptColorForTheme(preferences?.completed_primary_color || FALLBACK_COLOR, resolvedTheme);
        }
        const lvl = getLevelByName(name);
        return adaptColorForTheme(lvl?.color || FALLBACK_COLOR, resolvedTheme);
    };

    const getGoalIcon = (goal) => {
        if (!goal) return 'circle';
        if (typeof goal === 'object') {
            const customIcon = goal?.icon || goal?.attributes?.icon;
            if (customIcon) return customIcon;
        }
        if (goal?.level?.icon) return goal.level.icon;
        if (goal?.level_id) {
            const lvl = getLevelById(goal.level_id);
            if (lvl?.icon) return lvl.icon;
        }
        if (typeof goal === 'string') {
            if (goal === 'Completed') return 'check';
            const normalizedName = goal.replace(/([A-Z])/g, ' $1').trim();
            const lvl = getLevelByName(normalizedName) || getLevelByName(goal);
            if (lvl?.icon) return lvl.icon;
        }
        // Try level_name field (serialized goals include this but not the full level object)
        if (goal?.level_name) {
            const lvl = getLevelByName(goal.level_name);
            if (lvl?.icon) return lvl.icon;
        }
        // Try type field (e.g. 'ImmediateGoal') as a name lookup fallback
        if (goal?.type) {
            const normalizedName = goal.type.replace(/([A-Z])/g, ' $1').trim();
            const lvl = getLevelByName(normalizedName) || getLevelByName(goal.type);
            if (lvl?.icon) return lvl.icon;
        }
        return 'circle'; // absolute fallback
    };

    // Helpers relying on getGoalColor:
    const getGoalSecondaryColor = (goal) => {
        // Handle Completed string first
        if (goal === 'Completed') {
            if (preferences?.completed_secondary_color) return preferences.completed_secondary_color;
            const primary = getGoalColor(goal);
            return adjustBrightness(primary, -0.6);
        }
        // Resolve through the effective level list. A customized/scoped level can
        // have a different ID from the base level still referenced by the goal,
        // so the shared resolver also recovers by level name and canonical type.
        const level = _resolveLevel(goal);
        if (level?.secondary_color) return level.secondary_color;

        // Fallback: auto-derive from primary
        const primary = getGoalColor(goal);
        return adjustBrightness(primary, -0.6);
    };

    const getGoalTextColor = (goal) => {
        // Calculate contrast. If bright primary, use dark text. If dark primary, use light text.
        const hex = getGoalColor(goal).replace('#', '');
        const r = parseInt(hex.substr(0, 2), 16);
        const g = parseInt(hex.substr(2, 2), 16);
        const b = parseInt(hex.substr(4, 2), 16);
        const yiq = ((r * 299) + (g * 587) + (b * 114)) / 1000;
        return (yiq >= 128) ? '#1a1a1a' : '#FFFFFF';
    };

    const getGoalColorDark = (goal) => adjustBrightness(getGoalColor(goal), -0.2);

    const getCompletionColor = () => getGoalColor('Completed');

    /**
     * Get full level characteristics for a goal type.
     * Returns all DB-driven characteristics merged from the level.
     */
    const getLevelCharacteristics = (goalOrType) => {
        const level = _resolveLevel(goalOrType);
        if (!level) return {};
        return {
            id: level.id,
            name: level.name,
            track_activities: level.track_activities ?? true,
            requires_smart: level.requires_smart ?? false,
            deadline_min_value: level.deadline_min_value,
            deadline_min_unit: level.deadline_min_unit,
            deadline_max_value: level.deadline_max_value,
            deadline_max_unit: level.deadline_max_unit,
            max_children: level.max_children,

            description_required: level.description_required ?? false,
            default_deadline_offset_value: level.default_deadline_offset_value,
            default_deadline_offset_unit: level.default_deadline_offset_unit,
            sort_children_by: level.sort_children_by,
            uses_reviews: level.uses_reviews ?? false,
            review_cadence_value: level.review_cadence_value ?? null,
            review_cadence_unit: level.review_cadence_unit ?? null,
        };
    };


    const getDeadlineConstraints = (goalOrType) => {
        const chars = getLevelCharacteristics(goalOrType);
        return {
            minValue: chars.deadline_min_value,
            minUnit: chars.deadline_min_unit,
            maxValue: chars.deadline_max_value,
            maxUnit: chars.deadline_max_unit,
        };
    };

    // Internal helper to resolve a goal/type to a level object
    const _resolveLevel = (goalOrType) => resolveGoalLevel(goalLevels, goalOrType);

    const value = {
        goalLevels,
        isLoading,
        error,
        getLevelById,
        getLevelByName,
        getGoalColor,
        getColorByName,
        getGoalIcon,
        getGoalSecondaryColor,
        getGoalTextColor,
        getGoalColorDark,
        getCompletionColor,
        getLevelCharacteristics,
        getDeadlineConstraints,
        updateGoalLevel: updateGoalLevelMutation.mutateAsync,
        resetGoalLevel: resetGoalLevelMutation.mutateAsync
    };

    return (
        <GoalLevelsContext.Provider value={value}>
            {children}
        </GoalLevelsContext.Provider>
    );
}

export const useGoalLevels = () => {
    const context = useContext(GoalLevelsContext);
    if (!context) {
        throw new Error("useGoalLevels must be used within a GoalLevelsProvider");
    }
    return context;
};
