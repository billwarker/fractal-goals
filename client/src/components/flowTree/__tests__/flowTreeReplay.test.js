import { describe, expect, it } from 'vitest';

import {
    buildReplayTimeline,
    deriveReplayGoalTimeStatsAt,
    deriveReplaySessionMetricsAt,
    progressToReplayTime,
    replayTimeToProgress,
} from '../flowTreeReplay';

describe('flowTreeReplay', () => {
    it('clamps child creation times so children never sprout before their parent', () => {
        const nodes = [
            { id: 'root', data: { label: 'Root', created_at: '2026-01-10T00:00:00Z', completed: false } },
            { id: 'child', data: { label: 'Child', created_at: '2026-01-01T00:00:00Z', completed: true, completed_at: '2026-01-20T00:00:00Z' } },
        ];
        const edges = [{ id: 'e1', source: 'root', target: 'child' }];

        const timeline = buildReplayTimeline(nodes, edges);
        const rootTiming = timeline.nodeTimings.get('root');
        const childTiming = timeline.nodeTimings.get('child');

        expect(childTiming.createdAt).toBe(rootTiming.createdAt);
        expect(childTiming.completedAt).toBe(new Date('2026-01-20T00:00:00Z').getTime());
        expect(timeline.events.map((e) => `${e.nodeId}:${e.kind}`)).toEqual([
            'root:created',
            'child:created',
            'child:completed',
        ]);
    });

    it('ignores stale completed_at on uncompleted goals', () => {
        const nodes = [
            { id: 'root', data: { label: 'Root', created_at: '2026-01-01T00:00:00Z', completed: false, completed_at: '2026-01-05T00:00:00Z' } },
        ];

        const timeline = buildReplayTimeline(nodes, []);
        expect(timeline.nodeTimings.get('root').completedAt).toBeNull();
        expect(timeline.events).toHaveLength(1);
    });

    it('maps progress in both calendar and event-step pacing modes', () => {
        const nodes = [
            { id: 'a', data: { label: 'A', created_at: '2026-01-01T00:00:00Z', completed: false } },
            { id: 'b', data: { label: 'B', created_at: '2026-01-02T00:00:00Z', completed: false } },
            { id: 'c', data: { label: 'C', created_at: '2026-06-01T00:00:00Z', completed: false } },
        ];
        const edges = [
            { id: 'e1', source: 'a', target: 'b' },
            { id: 'e2', source: 'a', target: 'c' },
        ];
        const timeline = buildReplayTimeline(nodes, edges);

        // At 50% progress in event mode, we land directly on the middle event (Jan 2).
        expect(progressToReplayTime(timeline, 0.5, 'events')).toBe(new Date('2026-01-02T00:00:00Z').getTime());
        // In calendar mode, 50% progress is halfway between Jan 1 and Jun 1 (mid-March).
        expect(progressToReplayTime(timeline, 0.5, 'calendar')).toBeGreaterThan(new Date('2026-03-01T00:00:00Z').getTime());
        expect(replayTimeToProgress(timeline, timeline.endTime, 'calendar')).toBe(1);
    });

    it('derives cumulative and rolling-window session/instance metrics at a replay timestamp', () => {
        const day = 24 * 60 * 60 * 1000;
        const t0 = new Date('2026-01-01T12:00:00Z').getTime();
        const summary = {
            window_days: 7,
            session_events: [
                [t0, 1800, 1],
                [t0 + (10 * day), 3600, 0],
                [t0 + (20 * day), 2400, 1],
            ],
            instance_events: [
                [t0, 900, ['goal-1']],
                [t0 + (10 * day), 1200, ['goal-2']],
                [t0 + (20 * day), 600, ['goal-3']],
            ],
        };

        const atDay12 = deriveReplaySessionMetricsAt(summary, t0 + (12 * day), 7);
        expect(atDay12.summary).toEqual({
            window_days: 7,
            completed_sessions_count: 2,
            completed_instances_count: 2,
            total_session_duration_seconds: 5400,
            total_instance_duration_seconds: 2100,
            recent_sessions_count: 1,
            recent_instances_count: 1,
            recent_session_duration_seconds: 3600,
            program_sessions_count: 1,
            recent_program_sessions_count: 0,
        });
        expect(Array.from(atDay12.recentEvidenceGoalIds)).toEqual(['goal-2']);
    });

    it('rolls up per-goal replay time stats to ancestors without double-counting', () => {
        const day = 24 * 60 * 60 * 1000;
        const t0 = new Date('2026-01-01T12:00:00Z').getTime();
        const summary = {
            window_days: 7,
            instance_events: [
                [t0, 600, ['leaf-1']],
                [t0 + (2 * day), 1200, ['leaf-1', 'branch-1']],
                [t0 + (10 * day), 1800, ['leaf-2']],
            ],
        };
        const parentById = new Map([
            ['leaf-1', 'branch-1'],
            ['branch-1', 'root'],
            ['leaf-2', 'branch-2'],
            ['branch-2', 'root'],
        ]);

        const allTimeStats = deriveReplayGoalTimeStatsAt(summary, t0 + (12 * day), {
            windowDays: 7,
            allTime: true,
            parentById,
        });
        expect(allTimeStats.goals['leaf-1'].seconds).toBe(1800);
        // Second event touched both leaf-1 and branch-1, but must only count once on branch-1.
        expect(allTimeStats.goals['branch-1'].seconds).toBe(1800);
        expect(allTimeStats.goals['branch-2'].seconds).toBe(1800);
        expect(allTimeStats.goals.root.seconds).toBe(3600);

        const windowedStats = deriveReplayGoalTimeStatsAt(summary, t0 + (12 * day), {
            windowDays: 7,
            allTime: false,
            parentById,
        });
        expect(windowedStats.goals['branch-1']).toBeUndefined();
        expect(windowedStats.goals['branch-2'].seconds).toBe(1800);
    });
});
