const ROOT_KEY = '__root__';
const UNGROUPED_KEY = '__ungrouped__';

export { ROOT_KEY, UNGROUPED_KEY };

export function toSelectionSet(value) {
    return new Set(Array.isArray(value) ? value.filter(Boolean) : []);
}

/** An activity picked or unpicked: alone when `single` (picking the only one clears it), else added or removed. */
export function toggleActivitySelection(activityIds, activityId, single) {
    if (single) return activityIds.has(activityId) && activityIds.size === 1 ? new Set() : new Set([activityId]);
    const next = new Set(activityIds);
    if (next.has(activityId)) next.delete(activityId);
    else next.add(activityId);
    return next;
}

/** Toggle a whole group: its activities join or leave with it. */
export function toggleGroupSelection({ groupIds, activityIds, groupId, getActivityIdsForGroup }) {
    const nextGroupIds = new Set(groupIds);
    const nextActivityIds = new Set(activityIds);
    const removing = nextGroupIds.has(groupId);
    if (removing) nextGroupIds.delete(groupId);
    else nextGroupIds.add(groupId);
    getActivityIdsForGroup(groupId).forEach((activityId) => (
        removing ? nextActivityIds.delete(activityId) : nextActivityIds.add(activityId)
    ));
    return { groupIds: nextGroupIds, activityIds: nextActivityIds };
}

export function isActivityPickerEmpty({
    isSearching,
    currentGroups,
    currentActivities,
    rootUngroupedActivities,
    recursiveActivityCounts,
}) {
    if (isSearching || currentActivities.length > 0 || rootUngroupedActivities.length > 0) return false;
    return !currentGroups.some((group) => (recursiveActivityCounts[group.id] || 0) > 0);
}

export function formatActivityPickerSelectionSummary(
    activityCount,
    groupCount,
    itemLabelSingular,
    itemLabelPlural
) {
    if (activityCount + groupCount === 0) return 'None selected';
    return [
        activityCount ? `${activityCount} ${activityCount === 1 ? itemLabelSingular : itemLabelPlural}` : null,
        groupCount ? `${groupCount} group${groupCount === 1 ? '' : 's'}` : null,
    ].filter(Boolean).join(', ');
}

export function resolveActivityPickerBrowseState(
    model,
    { flatActivityList, manualBrowseGroupId, initialBrowseGroupId }
) {
    const browseGroupId = flatActivityList ? null : manualBrowseGroupId === undefined
        ? (initialBrowseGroupId && model.normalizedGroupMap[initialBrowseGroupId] ? initialBrowseGroupId : null)
        : manualBrowseGroupId;
    return {
        browseGroupId,
        currentGroups: flatActivityList ? [] : (model.childGroupsByParent[browseGroupId || ROOT_KEY] || []),
        currentActivities: flatActivityList
            ? sortByOrderThenName(model.activities)
            : (browseGroupId ? (model.activitiesByGroup[browseGroupId] || []) : []),
        rootUngroupedActivities: flatActivityList || browseGroupId ? [] : model.ungroupedActivities,
    };
}

export function sortByOrderThenName(items = []) {
    return [...items].sort((a, b) => {
        if ((a?.sort_order || 0) !== (b?.sort_order || 0)) {
            return (a?.sort_order || 0) - (b?.sort_order || 0);
        }
        return (a?.name || '').localeCompare(b?.name || '');
    });
}

export function normalizeSearchText(value) {
    return String(value || '').trim().toLowerCase();
}

function normalizeNameForMatch(value) {
    return normalizeSearchText(value).replace(/\s+/g, ' ');
}

// Decides whether the search term should be offered as the name of a new definition:
// 'empty' when nothing matched, 'append' when only partial matches exist, 'none' when a
// definition with that exact name already exists (or there is no search term).
export function getCreateFromSearchState({ searchText, results = [], allActivities = [] }) {
    const seedName = String(searchText || '').trim().replace(/\s+/g, ' ');
    if (!seedName) return { seedName: '', mode: 'none' };

    const matchKey = normalizeNameForMatch(seedName);
    const hasExactMatch = allActivities.some((activity) => normalizeNameForMatch(activity?.name) === matchKey);
    if (hasExactMatch) return { seedName, mode: 'none' };

    return { seedName, mode: results.length > 0 ? 'append' : 'empty' };
}

export function buildActivityPickerModel(activities = [], activityGroups = []) {
    const safeActivities = (Array.isArray(activities) ? activities : []).filter(Boolean);
    const safeGroups = (Array.isArray(activityGroups) ? activityGroups : []).filter(Boolean);

    const groupMap = {};
    safeGroups.forEach((group) => {
        groupMap[group.id] = group;
    });

    const normalizedGroups = safeGroups.map((group) => ({
        ...group,
        normalized_parent_id: group.parent_id && groupMap[group.parent_id]
            ? group.parent_id
            : ROOT_KEY,
    }));

    const normalizedGroupMap = {};
    normalizedGroups.forEach((group) => {
        normalizedGroupMap[group.id] = group;
    });

    const childGroupsByParent = {};
    sortByOrderThenName(normalizedGroups).forEach((group) => {
        const parentId = group.normalized_parent_id || ROOT_KEY;
        if (!childGroupsByParent[parentId]) childGroupsByParent[parentId] = [];
        childGroupsByParent[parentId].push(group);
    });

    const activitiesByGroup = {};
    sortByOrderThenName(safeActivities).forEach((activity) => {
        const groupId = activity.group_id && groupMap[activity.group_id]
            ? activity.group_id
            : UNGROUPED_KEY;
        if (!activitiesByGroup[groupId]) activitiesByGroup[groupId] = [];
        activitiesByGroup[groupId].push(activity);
    });

    const recursiveActivityCounts = {};
    const visiting = new Set();
    const computeGroupCount = (groupId) => {
        if (!groupId) return 0;
        if (recursiveActivityCounts[groupId] != null) return recursiveActivityCounts[groupId];
        if (visiting.has(groupId)) return 0;
        visiting.add(groupId);
        const direct = activitiesByGroup[groupId]?.length || 0;
        const nested = (childGroupsByParent[groupId] || [])
            .reduce((sum, child) => sum + computeGroupCount(child.id), 0);
        recursiveActivityCounts[groupId] = direct + nested;
        visiting.delete(groupId);
        return recursiveActivityCounts[groupId];
    };

    normalizedGroups.forEach((group) => computeGroupCount(group.id));

    const getDescendantGroupIds = (groupId) => {
        const ids = [];
        const queue = [groupId];
        const seen = new Set();
        while (queue.length > 0) {
            const current = queue.shift();
            if (!current || seen.has(current)) continue;
            seen.add(current);
            ids.push(current);
            (childGroupsByParent[current] || []).forEach((child) => queue.push(child.id));
        }
        return ids;
    };

    const getActivityIdsForGroup = (groupId, { recursive = true } = {}) => {
        const groupIds = recursive ? getDescendantGroupIds(groupId) : [groupId];
        return groupIds.flatMap((id) => activitiesByGroup[id] || []).map((activity) => activity.id);
    };

    const getBreadcrumb = (groupId) => {
        const crumbs = [];
        let cursor = normalizedGroupMap[groupId];
        const seen = new Set();
        while (cursor && !seen.has(cursor.id)) {
            seen.add(cursor.id);
            crumbs.unshift(cursor);
            const parentId = cursor.normalized_parent_id;
            cursor = parentId && parentId !== ROOT_KEY ? normalizedGroupMap[parentId] : null;
        }
        return crumbs;
    };

    const getGroupSearchText = (groupId) => {
        const breadcrumb = getBreadcrumb(groupId);
        return normalizeSearchText(breadcrumb.map((group) => group.name).join(' '));
    };

    const searchActivities = (rawQuery) => {
        const query = normalizeSearchText(rawQuery);
        if (!query) return [];

        const matchedActivityIds = new Set();
        normalizedGroups.forEach((group) => {
            const groupSearchText = getGroupSearchText(group.id);
            if (groupSearchText.includes(query)) {
                getActivityIdsForGroup(group.id).forEach((activityId) => matchedActivityIds.add(activityId));
            }
        });

        safeActivities.forEach((activity) => {
            const activitySearchText = normalizeSearchText([
                activity.name,
                activity.type,
                activity.group_id ? getGroupSearchText(activity.group_id) : '',
            ].filter(Boolean).join(' '));

            if (activitySearchText.includes(query)) {
                matchedActivityIds.add(activity.id);
            }
        });

        return sortByOrderThenName(safeActivities.filter((activity) => matchedActivityIds.has(activity.id)));
    };

    return {
        activities: safeActivities,
        activityGroups: safeGroups,
        groupMap,
        normalizedGroups,
        normalizedGroupMap,
        childGroupsByParent,
        activitiesByGroup,
        recursiveActivityCounts,
        ungroupedActivities: activitiesByGroup[UNGROUPED_KEY] || [],
        getActivityIdsForGroup,
        getBreadcrumb,
        getGroupSearchText,
        searchActivities,
    };
}
