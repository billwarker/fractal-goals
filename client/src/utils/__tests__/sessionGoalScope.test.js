// @vitest-environment node
import { describe, expect, it } from 'vitest';

import {
    getCurrentSessionActivityDefIds,
    getCurrentSessionInstanceIds,
    mergeUniqueIds,
} from '../sessionGoalScope';

describe('sessionGoalScope', () => {
    it('deduplicates and normalizes ids', () => {
        expect(mergeUniqueIds(['a', 1], [1, 'b', null])).toEqual(['a', '1', 'b']);
    });

    it('collects visible session instance ids from sections', () => {
        expect(getCurrentSessionInstanceIds({
            sections: [
                { activity_ids: ['inst-1'] },
                { activity_ids: ['inst-2', null] },
            ],
        })).toEqual(new Set(['inst-1', 'inst-2']));
    });

    it('collects visible instance ids from canonical typed section items, circuit members included', () => {
        const circuitRuns = [{
            id: 'circuit-1',
            // A slot holds the instance of an activity with sets; set-free members hold their own.
            slots: [{ id: 'slot-1', activity_instance_id: 'member-sets' }, { id: 'slot-2', activity_instance_id: null }],
            rounds: [
                { id: 'round-1', members: [{ activity_instance_id: null }, { activity_instance_id: 'member-r1' }] },
                { id: 'round-2', members: [{ activity_instance_id: null }, { activity_instance_id: 'member-r2' }] },
            ],
        }];
        expect(getCurrentSessionInstanceIds({
            sections: [{ items: [
                { type: 'activity', activity_instance_id: 'inst-1' },
                { type: 'circuit', circuit_run_id: 'circuit-1' },
            ] }],
        }, circuitRuns)).toEqual(new Set(['inst-1', 'member-sets', 'member-r1', 'member-r2']));
    });

    it('leaves out a circuit whose run has not loaded', () => {
        expect(getCurrentSessionInstanceIds({
            sections: [{ items: [{ type: 'circuit', circuit_run_id: 'circuit-1' }] }],
        })).toEqual(new Set());
    });

    it('counts circuit members\' activity definitions as in the session', () => {
        expect(getCurrentSessionActivityDefIds({
            activityInstances: [
                { id: 'inst-1', activity_definition_id: 'activity-1' },
                { id: 'member-1', activity_definition_id: 'pike-push-ups' },
                { id: 'deleted-member', activity_definition_id: 'gone', deleted_at: '2026-12-01T00:00:00Z' },
            ],
            localSessionData: { sections: [{ items: [
                { type: 'activity', activity_instance_id: 'inst-1' },
                { type: 'circuit', circuit_run_id: 'run-1' },
            ] }] },
            circuitRuns: [{ id: 'run-1', slots: [], rounds: [{ members: [
                { activity_instance_id: 'member-1' }, { activity_instance_id: 'deleted-member' },
            ] }] }],
        })).toEqual(new Set(['activity-1', 'pike-push-ups']));
    });

    it('filters activity definitions through visible section instance ids', () => {
        expect(getCurrentSessionActivityDefIds({
            activityInstances: [
                { id: 'inst-1', activity_definition_id: 'activity-1' },
                { id: 'stale-inst', activity_definition_id: 'activity-stale' },
            ],
            localSessionData: { sections: [{ activity_ids: ['inst-1'] }] },
            sessionGoalsView: { session_activity_ids: ['activity-stale'] },
        })).toEqual(new Set(['activity-1']));
    });

    it('falls back to the goals view when activity instances are not loaded', () => {
        expect(getCurrentSessionActivityDefIds({
            activityInstances: null,
            localSessionData: null,
            sessionGoalsView: { session_activity_ids: ['activity-1'] },
        })).toEqual(new Set(['activity-1']));
    });
});
