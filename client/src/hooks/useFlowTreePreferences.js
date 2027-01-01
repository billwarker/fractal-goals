import { useCallback, useEffect, useMemo, useRef, useState } from 'react';

import { useAuth } from '../contexts/AuthContext';
import { isDemoMode } from '../demo/demoMode';
import { getSupportSession, useSupportSession } from '../support/supportSession';
import { authApi } from '../utils/api';
import {
    readLocalStorageValue,
    removeLocalStorageValue,
    writeLocalStorageValue,
} from '../utils/localPreferences';

const STORAGE_KEY = 'flowtree-view-settings';
const STORAGE_VERSION = 2;
const ACCOUNT_SAVE_DELAY_MS = 1000;
const DEFAULT_VIEW_SETTINGS = Object.freeze({
    fadeInactiveBranches: false,
    hideInactiveGoals: false,
    hideCompletedGoals: false,
    showMetricsOverlay: false,
    semanticZoom: true,
    hoverSpotlight: true,
    showLevelGuides: true,
    // Each edge's share of its siblings' activity time (planning/inheritance-and-flowtree-time-2026-12.md).
    showTimeSplit: true,
    timeSplitAllTime: false,
    showEffortHeatmap: true,
});

function normalizeStoredPreferences(rawValue) {
    if (!rawValue) return null;
    const parsed = typeof rawValue === 'string' ? JSON.parse(rawValue) : rawValue;
    const storedViewSettings = parsed?.viewSettings || parsed;
    const viewSettings = {};
    Object.keys(DEFAULT_VIEW_SETTINGS).forEach((key) => {
        if (typeof storedViewSettings?.[key] === 'boolean') viewSettings[key] = storedViewSettings[key];
    });

    return {
        goalsViewMode: ['tree', 'hierarchy', 'radial'].includes(parsed?.goalsViewMode) ? parsed.goalsViewMode : null,
        scopedProgramId: parsed?.scopedProgramId == null ? null : String(parsed.scopedProgramId),
        viewSettings,
    };
}

// The account copy (user.preferences.flowtree_views[rootId]) carries the layout mode and
// filters. A published demo and its landing preview open on the owner's copy.
function toAccountView(viewSettings, scopedProgramId, goalsViewMode = null) {
    return {
        ...(['tree', 'hierarchy', 'radial'].includes(goalsViewMode) ? { goalsViewMode } : {}),
        ...(scopedProgramId ? { scopedProgramId: String(scopedProgramId) } : {}),
        viewSettings: { ...DEFAULT_VIEW_SETTINGS, ...viewSettings },
    };
}

function sameAccountView(left, right, fallbackGoalsViewMode = null) {
    const normalized = normalizeStoredPreferences(right);
    if (!normalized) return false;
    return JSON.stringify(left) === JSON.stringify(
        toAccountView(
            normalized.viewSettings,
            normalized.scopedProgramId,
            normalized.goalsViewMode || fallbackGoalsViewMode,
        )
    );
}

/**
 * The account's copy of one fractal's view and a saver for it, for useFlowTreePreferences.
 * Synced so a published demo opens with these filters; the demo's guest has no account to save to.
 */
export function useAccountFlowTreeView(rootId) {
    const { user, setUser } = useAuth();
    const supportSession = useSupportSession();
    // A support session shows the viewed account's views and saves to neither account.
    const accountUserId = user && !user.isDemo && !supportSession ? user.id : null;
    const saveAccountView = useCallback((viewRootId, view) => {
        if (!accountUserId) return;
        authApi.updatePreferences({ preferences: { flowtree_views: { [viewRootId]: view } } })
            .then((response) => {
                if (response?.data?.id === accountUserId) setUser?.(response.data);
            })
            .catch(() => {
                // This device keeps the view; the account catches up on the next change.
            });
    }, [accountUserId, setUser]);
    const views = (supportSession ? supportSession.target?.preferences : user?.preferences)?.flowtree_views;
    return { accountView: views?.[rootId] || null, saveAccountView };
}

/**
 * Goals page view preferences for one fractal. This device's copy wins; without one, the
 * account's copy (`accountView`) seeds it. `saveAccountView` receives filter changes.
 * The demo keeps no device copy: every visit opens on the published view, which a copy
 * left by an earlier visit (same guest id, same snapshot root ids) would otherwise override.
 */
export function useFlowTreePreferences({
    rootId,
    userId,
    defaultGoalsViewMode,
    accountView = null,
    saveAccountView = null,
}) {
    const [goalsViewMode, setGoalsViewMode] = useState(defaultGoalsViewMode);
    const [viewSettings, setViewSettings] = useState(DEFAULT_VIEW_SETTINGS);
    const [scopedProgramId, setScopedProgramId] = useState(null);
    const [isHydrated, setIsHydrated] = useState(false);
    const shouldPreservePreferencesRef = useRef(false);
    const storageKey = useMemo(
        () => rootId ? `${STORAGE_KEY}:${userId || 'anonymous'}:${rootId}` : null,
        [rootId, userId]
    );
    const legacyStorageKey = useMemo(() => rootId ? `${STORAGE_KEY}:${rootId}` : null, [rootId]);
    // Read when a fractal hydrates, so a saved copy coming back doesn't reset the view.
    const accountViewRef = useRef(accountView);
    useEffect(() => {
        accountViewRef.current = accountView;
    }, [accountView]);

    useEffect(() => {
        shouldPreservePreferencesRef.current = false;
        setIsHydrated(false);
        setGoalsViewMode(defaultGoalsViewMode);
        setViewSettings(DEFAULT_VIEW_SETTINGS);
        setScopedProgramId(null);
        if (!storageKey) {
            setIsHydrated(true);
            return;
        }

        try {
            const keepsDeviceCopy = !isDemoMode() && !getSupportSession();
            // Clears what demo and support visits wrote before they stopped keeping a copy.
            if (!keepsDeviceCopy) removeLocalStorageValue(storageKey);
            const normalized = normalizeStoredPreferences(
                (keepsDeviceCopy && (readLocalStorageValue(storageKey) || readLocalStorageValue(legacyStorageKey)))
                || accountViewRef.current
            );
            if (normalized) {
                shouldPreservePreferencesRef.current = Boolean(
                    normalized.goalsViewMode
                    || normalized.scopedProgramId
                    || Object.keys(normalized.viewSettings).length
                );
                setViewSettings((current) => ({ ...current, ...normalized.viewSettings }));
                if (normalized.goalsViewMode) setGoalsViewMode(normalized.goalsViewMode);
                setScopedProgramId(normalized.scopedProgramId);
            }
        } catch {
            // Ignore stale or malformed preference data.
        } finally {
            setIsHydrated(true);
        }
    }, [defaultGoalsViewMode, legacyStorageKey, storageKey]);

    useEffect(() => {
        if (!storageKey || !isHydrated || isDemoMode() || getSupportSession()) return;
        writeLocalStorageValue(storageKey, JSON.stringify({
            version: STORAGE_VERSION,
            goalsViewMode,
            scopedProgramId,
            viewSettings,
        }));
    }, [goalsViewMode, isHydrated, scopedProgramId, storageKey, viewSettings]);

    useEffect(() => {
        if (!rootId || !isHydrated || !saveAccountView) return undefined;
        const view = toAccountView(viewSettings, scopedProgramId, goalsViewMode);
        if (sameAccountView(view, accountViewRef.current, defaultGoalsViewMode)) return undefined;
        const timer = setTimeout(() => {
            accountViewRef.current = view;
            saveAccountView(rootId, view);
        }, ACCOUNT_SAVE_DELAY_MS);
        return () => clearTimeout(timer);
    }, [defaultGoalsViewMode, goalsViewMode, isHydrated, rootId, saveAccountView, scopedProgramId, viewSettings]);

    return {
        goalsViewMode,
        scopedProgramId,
        setGoalsViewMode,
        setScopedProgramId,
        setViewSettings,
        shouldPreservePreferencesRef,
        viewSettings,
    };
}
