// @vitest-environment node
import { describe, expect, it } from 'vitest';

import { buildGraphPresentation } from '../flowTreeGraphUtils';
import {
    edgeStatsLines, formatActivityDuration, formatLastActivity, formatShare, showsShareLabel, siblingShares,
} from '../flowTreeTimeStats';

const NOW = Date.parse('2026-12-18T12:00:00Z');

describe('flowTreeTimeStats', () => {
    it('splits each parent\'s children by their share of the siblings\' summed time', () => {
        const shares = siblingShares(new Map([['root', ['fl', 'hspu', 'idle']], ['fl', ['tuck']], ['hspu', []]]), {
            fl: { seconds: 1620, last_activity_at: '2026-12-17T10:00:00Z' }, hspu: { seconds: 420 }, tuck: { seconds: 1500 },
        });
        expect(shares['root-fl']).toEqual({ share: 1620 / 2040, seconds: 1620, lastActivityAt: '2026-12-17T10:00:00Z', siblingCount: 3 });
        expect(shares['root-idle'].share).toBe(0);
        expect(shares['fl-tuck']).toMatchObject({ share: 1, siblingCount: 1 });
        expect(showsShareLabel(shares['root-fl'])).toBe(true);
        expect(showsShareLabel(shares['fl-tuck'])).toBe(false);
        expect(siblingShares(new Map([['p', ['a', 'b']]]), {})['p-a'].share).toBeNull();
    });

    it('formats shares, durations and last activity', () => {
        expect([formatShare(null), formatShare(0), formatShare(0.004), formatShare(0.794)]).toEqual(['—', '0%', '<1%', '79%']);
        expect([0, 30, 2700, 3600, 8040].map(formatActivityDuration)).toEqual(['0m', '30s', '45m', '1h', '2h 14m']);
        expect(formatLastActivity(null, NOW)).toBe('never');
        expect(formatLastActivity('2026-12-18T08:00:00Z', NOW)).toBe('today');
        expect(formatLastActivity('2026-12-17T08:00:00Z', NOW)).toBe('yesterday');
        expect(formatLastActivity('2026-12-15T08:00:00Z', NOW)).toBe('3 days ago');
        expect(formatLastActivity('2026-11-20T08:00:00Z', NOW)).toBe('4 weeks ago');
        expect(formatLastActivity('2025-11-20T08:00:00Z', NOW)).toBe('1 year ago');
    });

    it('words the edge details', () => {
        expect(edgeStatsLines({
            childName: 'Front Lever', parentName: 'Calisthenics', seconds: 8040, share: 0.38,
            lastActivityAt: '2026-12-15T08:00:00Z', windowDays: 30,
        }, NOW)).toEqual({
            title: 'Front Lever',
            time: '2h 14m of activity in the last 30 days',
            share: "38% of Calisthenics's branch",
            last: 'Last activity 3 days ago',
        });
        expect(edgeStatsLines({ childName: 'Idle', parentName: 'Root', seconds: 0, share: null, lastActivityAt: null, windowDays: null }, NOW))
            .toMatchObject({ time: '0m of activity all time', share: 'No activity under Root all time', last: 'No activity yet' });
    });

    it('puts each edge\'s share on it in both layouts', () => {
        const treeData = { id: 'root', name: 'Root', type: 'UltimateGoal', children: [
            { id: 'a', name: 'A', type: 'LongTermGoal', children: [] },
            { id: 'b', name: 'B', type: 'LongTermGoal', children: [] },
        ] };
        const timeStats = { window_days: 7, goals: { a: { seconds: 300 }, b: { seconds: 100 } } };
        for (const layoutMode of ['tree', 'hierarchy']) {
            const graph = buildGraphPresentation({
                treeData, completedGoalColor: '#FFD700', viewSettings: {}, activities: [], activityGroups: [], programs: [],
                isMobile: false, layoutMode, timeStats,
            });
            const edge = graph.edges.find((candidate) => candidate.id === 'root-a');
            expect(edge.data.timeShare).toMatchObject({ share: 0.75, childName: 'A', parentName: 'Root', windowDays: 7 });
            // Not focusable: React Flow would announce it as "Edge from <id> to <id>"; the label is the way in.
            expect(edge.focusable).toBeUndefined();
        }
        const plain = buildGraphPresentation({
            treeData, completedGoalColor: '#FFD700', viewSettings: {}, activities: [], activityGroups: [], programs: [], isMobile: false,
        });
        expect(plain.edges.every((edge) => !edge.data?.timeShare)).toBe(true);
    });
});
