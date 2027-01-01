import { act, renderHook } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { setDemoMode } from '../../demo/demoMode';
import { useFlowTreePreferences } from '../useFlowTreePreferences';

const ACCOUNT_VIEW = {
    scopedProgramId: 'program-1',
    viewSettings: { hideInactiveGoals: true },
};

function renderPreferences(props = {}) {
    return renderHook((hookProps) => useFlowTreePreferences(hookProps), {
        initialProps: { rootId: 'root-1', userId: 'user-1', defaultGoalsViewMode: 'tree', ...props },
    });
}

describe('useFlowTreePreferences', () => {
    beforeEach(() => {
        localStorage.clear();
        vi.useFakeTimers();
    });

    afterEach(() => {
        setDemoMode(false);
        vi.useRealTimers();
    });

    it('opens on the account view when this device has none (a published demo)', () => {
        const saveAccountView = vi.fn();
        const { result } = renderPreferences({ accountView: ACCOUNT_VIEW, saveAccountView });

        expect(result.current.viewSettings.hideInactiveGoals).toBe(true);
        expect(result.current.viewSettings.hideCompletedGoals).toBe(false);
        expect(result.current.scopedProgramId).toBe('program-1');
        expect(result.current.goalsViewMode).toBe('tree');
        expect(result.current.shouldPreservePreferencesRef.current).toBe(true);

        act(() => vi.advanceTimersByTime(2000));
        expect(saveAccountView).not.toHaveBeenCalled();
    });

    it('lets this device override the account view', () => {
        localStorage.setItem('flowtree-view-settings:user-1:root-1', JSON.stringify({
            viewSettings: { hideCompletedGoals: true },
        }));
        const { result } = renderPreferences({ accountView: ACCOUNT_VIEW });

        expect(result.current.viewSettings.hideCompletedGoals).toBe(true);
        expect(result.current.viewSettings.hideInactiveGoals).toBe(false);
    });

    it('in the demo, opens on the published view whatever an earlier visit left, and keeps no copy', () => {
        setDemoMode(true);
        const storageKey = 'flowtree-view-settings:demo:root-1';
        localStorage.setItem(storageKey, JSON.stringify({
            version: 2,
            scopedProgramId: null,
            viewSettings: { hideInactiveGoals: false, hideCompletedGoals: false },
        }));
        const { result } = renderPreferences({ userId: 'demo', accountView: ACCOUNT_VIEW });

        expect(result.current.viewSettings.hideInactiveGoals).toBe(true);
        expect(result.current.scopedProgramId).toBe('program-1');
        expect(localStorage.getItem(storageKey)).toBeNull();

        // A visitor's own changes last for the visit only.
        act(() => {
            result.current.setViewSettings((current) => ({ ...current, hideCompletedGoals: true }));
        });
        expect(result.current.viewSettings.hideCompletedGoals).toBe(true);
        expect(localStorage.getItem(storageKey)).toBeNull();
    });

    it('saves filter changes to the account after a pause', () => {
        const saveAccountView = vi.fn();
        const { result } = renderPreferences({ saveAccountView });

        act(() => {
            result.current.setViewSettings((current) => ({ ...current, fadeInactiveBranches: true }));
        });
        act(() => vi.advanceTimersByTime(500));
        act(() => {
            result.current.setViewSettings((current) => ({ ...current, hideCompletedGoals: true }));
        });
        act(() => vi.advanceTimersByTime(1000));

        expect(saveAccountView).toHaveBeenCalledTimes(1);
        expect(saveAccountView).toHaveBeenCalledWith('root-1', {
            goalsViewMode: 'tree',
            viewSettings: {
                fadeInactiveBranches: true,
                hideInactiveGoals: false,
                hideCompletedGoals: true,
                showMetricsOverlay: false,
                semanticZoom: true,
                hoverSpotlight: true,
                showLevelGuides: true,
                showTimeSplit: true,
                timeSplitAllTime: false,
                showEffortHeatmap: true,
            },
        });
    });

    it('syncs goalsViewMode changes (e.g. radial) to the account so published demos use it', () => {
        const saveAccountView = vi.fn();
        const { result } = renderPreferences({ saveAccountView });

        act(() => {
            result.current.setGoalsViewMode('radial');
        });
        act(() => vi.advanceTimersByTime(1000));

        expect(saveAccountView).toHaveBeenCalledTimes(1);
        expect(saveAccountView).toHaveBeenCalledWith('root-1', expect.objectContaining({
            goalsViewMode: 'radial',
        }));
    });
});
