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
