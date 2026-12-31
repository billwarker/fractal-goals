import { useCallback, useEffect, useRef } from 'react';

import { useTimezone } from '../contexts/TimezoneContext';
import { getISOYMDInTimezone } from '../utils/dateUtils';
import { addInterval } from '../utils/goalDeadlineRules';

/**
 * Creating a goal: start its due date at the level's default horizon (e.g. a Mid Term goal in
 * 3 months). It follows the chosen level while the field still holds that default, and never
 * replaces a date the user typed or cleared. Returns whether the field holds that default.
 */
export default function useLevelDefaultDeadline({ mode, levelConfig, deadline, setDeadline, enabled = true }) {
    const { timezone } = useTimezone();
    const prefilledRef = useRef(null);
    const value = levelConfig?.default_deadline_offset_value;
    const unit = value ? (levelConfig?.default_deadline_offset_unit || 'days') : null;

    useEffect(() => {
        if (mode !== 'create' || !enabled) {
            prefilledRef.current = null;
            return;
        }
        if (!value || !unit) {
            if (prefilledRef.current !== null && deadline === prefilledRef.current) {
                prefilledRef.current = null;
                setDeadline('');
            }
            return;
        }
        const untouched = deadline === '' ? prefilledRef.current === null : deadline === prefilledRef.current;
        if (!untouched) return;
        const today = getISOYMDInTimezone(new Date(), timezone || 'UTC');
        const next = addInterval(today, value, unit);
        if (next && next !== deadline) {
            prefilledRef.current = next;
            setDeadline(next);
        }
    // setDeadline is recreated each render by useGoalForm; the inputs that matter are listed.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [deadline, enabled, mode, timezone, unit, value]);

    return useCallback((candidate) => prefilledRef.current !== null && candidate === prefilledRef.current, []);
}
