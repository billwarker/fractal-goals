import {
    getGoalNodeActivityGroupIds,
    getGoalNodeChildren,
    getGoalNodeId,
} from './goalNodeModel';

const toId = (value) => (value == null ? null : String(value));

/**
 * Compute activities and activity groups associated directly with the parent goal
 * (including descendant subgroups of its linked groups), excluding the root UltimateGoal.
 */
export function getBranchActivityScope({
    treeData,
    parentGoalId,
    activityDefinitions = [],
    activityGroups = [],
    fetchedParentActivities = [],
    fetchedParentGroups = [],
}) {
    const empty = {
        activities: [],
        activityGroups: [],
        hasBranchScope: false,
    };
    if (!parentGoalId) return empty;

    const rootId = treeData ? toId(getGoalNodeId(treeData)) : null;
    const targetParentId = toId(parentGoalId);
    if (!targetParentId || (rootId && targetParentId === rootId)) return empty;

    const scopedGoalIds = new Set([targetParentId]);
    const fetchedActIds = new Set((fetchedParentActivities || []).map((a) => toId(a.id)).filter(Boolean));
    const groupsById = new Map((activityGroups || []).map((g) => [toId(g.id), g]));
    const branchLinkedGroupIds = new Set(
        (fetchedParentGroups || []).map((g) => toId(g.id)).filter((id) => id && groupsById.has(id)),
    );

    // 1. Groups linked directly on the parent goal node
    const visitNodes = (node) => {
        if (!node) return;
        const nodeId = toId(getGoalNodeId(node));
        if (scopedGoalIds.has(nodeId)) {
            getGoalNodeActivityGroupIds(node).forEach((groupId) => {
                if (groupsById.has(toId(groupId))) {
                    branchLinkedGroupIds.add(toId(groupId));
                }
            });
        }
        getGoalNodeChildren(node).forEach(visitNodes);
    };
    if (treeData) visitNodes(treeData);

    // 2. Groups whose own associated_goal_ids include the parent goal
    (activityGroups || []).forEach((group) => {
        const groupId = toId(group.id);
        if (!groupId) return;
        const linked = (group.associated_goal_ids || []).some((goalId) => scopedGoalIds.has(toId(goalId)));
        if (linked) branchLinkedGroupIds.add(groupId);
    });

    // 3. Expand linked groups to include all descendant subgroups
    const expandedLinkedGroupIds = new Set(branchLinkedGroupIds);
    const queue = [...branchLinkedGroupIds];
    while (queue.length > 0) {
        const currentId = queue.shift();
        (activityGroups || []).forEach((group) => {
            const gid = toId(group.id);
            if (group.parent_id && toId(group.parent_id) === currentId && !expandedLinkedGroupIds.has(gid)) {
                expandedLinkedGroupIds.add(gid);
                queue.push(gid);
            }
        });
    }

    // 4. Collect activities associated with the parent goal OR in its linked groups
    const scopedActivities = (activityDefinitions || []).filter((activity) => {
        if (fetchedActIds.has(toId(activity.id))) return true;
        const directMatch = (activity.associated_goal_ids || []).some((goalId) => scopedGoalIds.has(toId(goalId)));
        if (directMatch) return true;
        return Boolean(activity.group_id && expandedLinkedGroupIds.has(toId(activity.group_id)));
    });

    // 5. Include branch-linked groups + ancestor groups of any scoped activity/group so folders browse cleanly
    const visibleGroupIds = new Set(expandedLinkedGroupIds);
    const addAncestors = (groupId) => {
        let cursor = toId(groupId);
        const seen = new Set();
        while (cursor && !seen.has(cursor)) {
            seen.add(cursor);
            if (groupsById.has(cursor)) visibleGroupIds.add(cursor);
            const group = groupsById.get(cursor);
            cursor = group?.parent_id ? toId(group.parent_id) : null;
        }
    };
    expandedLinkedGroupIds.forEach(addAncestors);
    scopedActivities.forEach((activity) => {
        if (activity.group_id) addAncestors(activity.group_id);
    });

    const scopedGroups = (activityGroups || []).filter((group) => visibleGroupIds.has(toId(group.id)));

    return {
        activities: scopedActivities,
        activityGroups: scopedGroups,
        hasBranchScope: scopedActivities.length > 0 || scopedGroups.length > 0,
    };
}
