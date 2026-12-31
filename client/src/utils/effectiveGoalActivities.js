/**
 * services/effective_goal_activities.py on the client: which goals an activity counts toward.
 *
 * A goal's own activities are its direct links and the activities of its linked groups and their live
 * subgroups. A goal tracks its own, every descendant's, and (with `inherit_parent_activities`) its
 * parent's own. So an activity counts for each goal that owns it, every ancestor of those, and each
 * child of those that inherits from its parent. Pinned with the server and the iPhone
 * (GoalActivityLinks in SessionQuery.swift) by tests/fixtures/effective_goal_activities_cases.json.
 *
 * `goals` are flat records: { id, parent_id, inherit_parent_activities, associated_activity_ids,
 * associated_activity_group_ids }. `goalRecordsFromTree` reads them from a goal tree.
 */

const ids = (values) => (Array.isArray(values) ? values : []).filter((value) => value != null).map(String);

/** Flat goal records from a serialized goal tree (fields on the node or its `attributes`). */
export function goalRecordsFromTree(tree) {
    const records = [];
    const stack = tree ? [{ node: tree, parentId: null }] : [];
    while (stack.length) {
        const { node, parentId } = stack.pop();
        const attributes = node.attributes || {};
        const field = (key) => node[key] ?? attributes[key];
        const id = String(node.id ?? attributes.id);
        records.push({
            id,
            parent_id: parentId,
            inherit_parent_activities: Boolean(field('inherit_parent_activities')),
            associated_activity_ids: ids(field('associated_activity_ids')),
            associated_activity_group_ids: ids(field('associated_activity_group_ids')),
        });
        (node.children || []).forEach((child) => stack.push({ node: child, parentId: id }));
    }
    return records;
}

/** Goal id → its own activity ids: direct links, and its linked groups' with their live subgroups. */
function ownActivitiesByGoal(goals, groups, activities) {
    const liveGroups = (groups || []).filter((group) => !group.deleted_at);
    const childGroups = new Map();
    liveGroups.forEach((group) => {
        const parent = group.parent_id == null ? null : String(group.parent_id);
        if (!childGroups.has(parent)) childGroups.set(parent, []);
        childGroups.get(parent).push(String(group.id));
    });
    const liveGroupIds = new Set(liveGroups.map((group) => String(group.id)));
    const liveActivities = (activities || []).filter((activity) => !activity.deleted_at);
    const liveActivityIds = new Set(liveActivities.map((activity) => String(activity.id)));
    const activitiesByGroup = new Map();
    liveActivities.forEach((activity) => {
        if (activity.group_id == null) return;
        const group = String(activity.group_id);
        if (!activitiesByGroup.has(group)) activitiesByGroup.set(group, []);
        activitiesByGroup.get(group).push(String(activity.id));
    });

    const own = new Map();
    goals.forEach((goal) => {
        const result = new Set(ids(goal.associated_activity_ids).filter((id) => liveActivityIds.has(id)));
        const queue = ids(goal.associated_activity_group_ids).filter((id) => liveGroupIds.has(id));
        const seen = new Set();
        while (queue.length) {
            const group = queue.shift();
            if (seen.has(group)) continue;
            seen.add(group);
            queue.push(...(childGroups.get(group) || []));
            (activitiesByGroup.get(group) || []).forEach((id) => result.add(id));
        }
        own.set(String(goal.id), result);
    });
    return own;
}

/**
 * Activity id → sorted ids of the goals it counts toward, for each of `activityIds`. With
 * `includeAncestors: false`, only the goals that link it themselves and the children inheriting from them
 * (where to put something about the activity, rather than everything it rolls up to).
 */
export function effectiveGoalIdsByActivity({
    goals = [], groups = [], activities = [], activityIds = [], includeAncestors = true,
}) {
    const own = ownActivitiesByGoal(goals, groups, activities);
    const parentById = new Map(goals.map((goal) => [String(goal.id), goal.parent_id == null ? null : String(goal.parent_id)]));
    const childrenById = new Map();
    goals.forEach((goal) => {
        const parent = parentById.get(String(goal.id));
        if (!childrenById.has(parent)) childrenById.set(parent, []);
        childrenById.get(parent).push(goal);
    });

    const result = {};
    ids(activityIds).forEach((activityId) => {
        const goalIds = new Set();
        own.forEach((activitySet, owner) => {
            if (!activitySet.has(activityId)) return;
            // The owner and every ancestor track it.
            let current = owner;
            const visited = new Set();
            while (current != null && parentById.has(current) && !visited.has(current)) {
                visited.add(current);
                goalIds.add(current);
                current = includeAncestors ? parentById.get(current) : null;
            }
            // Children that inherit their parent's own activities.
            (childrenById.get(owner) || []).forEach((child) => {
                if (child.inherit_parent_activities) goalIds.add(String(child.id));
            });
        });
        result[activityId] = [...goalIds].sort();
    });
    return result;
}
