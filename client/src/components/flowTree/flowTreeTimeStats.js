/**
 * The FlowTree's time split (planning/inheritance-and-flowtree-time-2026-12.md): each child's share of its
 * siblings' activity time, and the edge details. Time comes from GET …/goals/time-stats, where an instance
 * counts in full for every goal it reaches, so a share is of the siblings' summed time. Ported by the iPhone's
 * GoalTimeStats.swift and checked against tests/fixtures/flow_tree_time_stats_cases.json.
 */

const DAY_MS = 86_400_000;

/**
 * Edge id (`${parentId}-${childId}`) → { share, seconds, lastActivityAt, siblingCount } for each parent's
 * children in `childrenByParent` (Map of parent id → child ids, every child, so filters don't move the
 * ratios). `share` is null when none of the siblings has time.
 */
export function siblingShares(childrenByParent, statsByGoal = {}) {
    const result = {};
    childrenByParent.forEach((childIds, parentId) => {
        const seconds = childIds.map((childId) => Number(statsByGoal[childId]?.seconds) || 0);
        const total = seconds.reduce((sum, value) => sum + value, 0);
        childIds.forEach((childId, index) => {
            result[`${parentId}-${childId}`] = {
                share: total > 0 ? seconds[index] / total : null,
                seconds: seconds[index],
                lastActivityAt: statsByGoal[childId]?.last_activity_at || null,
                siblingCount: childIds.length,
            };
        });
    });
    return result;
}

/** Whether an edge shows its share: an only child's is always 100%, and a branch with no time has none. */
export function showsShareLabel(timeShare) {
    return Boolean(timeShare && timeShare.share != null && timeShare.siblingCount > 1);
}

/** "38%", "<1%" for time that rounds to nothing, "0%", or "—" when no sibling has time. */
export function formatShare(share) {
    if (share == null) return '—';
    if (share > 0 && share < 0.005) return '<1%';
    return `${Math.round(share * 100)}%`;
}

/** "2h 14m", "45m", "30s", "0m". */
export function formatActivityDuration(seconds) {
    const whole = Math.max(0, Math.round(Number(seconds) || 0));
    if (whole === 0) return '0m';
    if (whole < 60) return `${whole}s`;
    const hours = Math.floor(whole / 3600);
    const minutes = Math.floor((whole % 3600) / 60);
    if (hours === 0) return `${minutes}m`;
    return minutes ? `${hours}h ${minutes}m` : `${hours}h`;
}

/** "today", "yesterday", "3 days ago", "2 weeks ago", "4 months ago", "1 year ago", or "never". */
export function formatLastActivity(iso, nowMs = Date.now()) {
    const at = iso ? new Date(iso).getTime() : NaN;
    if (!Number.isFinite(at)) return 'never';
    const days = Math.floor(Math.max(0, nowMs - at) / DAY_MS);
    if (days === 0) return 'today';
    if (days === 1) return 'yesterday';
    if (days < 14) return `${days} days ago`;
    if (days < 60) return `${Math.floor(days / 7)} weeks ago`;
    if (days < 365) return `${Math.floor(days / 30)} months ago`;
    const years = Math.floor(days / 365);
    return `${years} ${years === 1 ? 'year' : 'years'} ago`;
}

/** The edge details' lines, shared by the desktop tooltip, the phone's tap card and the iPhone. */
export function edgeStatsLines({ childName, parentName, seconds, share, lastActivityAt, windowDays }, nowMs = Date.now()) {
    const period = windowDays ? `in the last ${windowDays} days` : 'all time';
    return {
        title: childName,
        time: `${formatActivityDuration(seconds)} of activity ${period}`,
        share: share == null ? `No activity under ${parentName} ${period}` : `${formatShare(share)} of ${parentName}'s branch`,
        last: lastActivityAt ? `Last activity ${formatLastActivity(lastActivityAt, nowMs)}` : 'No activity yet',
    };
}

const HEATMAP_STOPS = [
    { t: 0.0, rgb: [59, 130, 246] },   // cool cobalt blue
    { t: 0.25, rgb: [6, 182, 212] },   // cyan / teal
    { t: 0.55, rgb: [245, 158, 11] },  // warm amber
    { t: 0.8, rgb: [249, 115, 22] },   // hot orange
    { t: 1.0, rgb: [239, 68, 68] },    // blazing coral-red
];

const HEATMAP_COLD_DORMANT = 'color-mix(in srgb, var(--color-brand-primary) 35%, var(--color-border))';

/**
 * Map a sibling time share (0..1, or null for dormant) to a thermal hot-cold stroke colour.
 */
export function getEffortHeatColor(share) {
    if (share == null || !Number.isFinite(share) || share <= 0) {
        return HEATMAP_COLD_DORMANT;
    }
    const clamped = Math.max(0, Math.min(1, share));
    for (let i = 0; i < HEATMAP_STOPS.length - 1; i += 1) {
        const left = HEATMAP_STOPS[i];
        const right = HEATMAP_STOPS[i + 1];
        if (clamped <= right.t) {
            const span = Math.max(right.t - left.t, 1e-6);
            const f = (clamped - left.t) / span;
            const r = Math.round(left.rgb[0] + ((right.rgb[0] - left.rgb[0]) * f));
            const g = Math.round(left.rgb[1] + ((right.rgb[1] - left.rgb[1]) * f));
            const b = Math.round(left.rgb[2] + ((right.rgb[2] - left.rgb[2]) * f));
            return `rgb(${r}, ${g}, ${b})`;
        }
    }
    const last = HEATMAP_STOPS[HEATMAP_STOPS.length - 1].rgb;
    return `rgb(${last[0]}, ${last[1]}, ${last[2]})`;
}
